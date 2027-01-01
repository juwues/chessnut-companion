#if DEBUG
import ChessDomain
import Foundation
import PlaySession

/// Wie es um die Verbindung zum zweiten iPhone steht und wo die Partie liegt, für Bilder davon.
enum DemoContact: String {
    case good = "verbunden", weak = "schwach", away = "weg", lost = "verloren", searching = "gesucht"
    /// Beide spielen hier oder am anderen, das andere wird dazugeholt, und beide haben für sich weitergespielt.
    case here = "hier", there = "zusehen", gathering = "dazuholen", conflict = "zwei-staende"
    /// Sie begann an diesem iPhone, ein zweites soll dazukommen.
    case sharing = "teilen"
    /// Nur er hat sie geöffnet, hier ist die Startseite zu sehen.
    case waiting = "wartet"

    @MainActor var record: GameRecord {
        if self == .sharing { return GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Ben", black: "Anna"), moves: Array(Demo.operaGame.prefix(13))) }
        var record = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: "Anna"))
        record.moves = Array(Demo.operaGame.prefix(self == .away || self == .there || self == .waiting ? 12 : 13))
        return record
    }

    /// Was der Nutzer sonst selbst antippt.
    @MainActor func prepare(_ model: AppModel) {
        guard let session = model.session else { return }
        switch self {
        case .here, .gathering:
            Task {
                // Erst sollen sich die beiden kennen.
                try? await Task.sleep(for: .seconds(1))
                session.playHere()
                if self == .gathering { session.playApart() }
            }
        case .sharing: model.share(session, as: .white)
        case .good, .weak, .away, .lost, .searching, .there, .conflict, .waiting: break
        }
    }

    /// Womit sich das andere iPhone meldet, wenn die Partie dort liegt.
    @MainActor fileprivate var claim: [String]? {
        switch self {
        case .there: Demo.operaGame.prefix(14).map(\.uci)
        case .conflict: Demo.operaGame.prefix(12).map(\.uci) + ["e1g1", "b8c6", "b1c3"]
        default: nil
        }
    }
}

/// Sitzt für UI-Tests am zweiten iPhone. Antwortet mit einfachen Zügen, bietet nach dem dritten Remis an und nimmt jeden Vorschlag an.
@MainActor
final class DemoPartner {
    /// Hält den Mitspieler am Leben, solange die App läuft. Für die Revanche kommt ein neuer.
    private static var current: DemoPartner?
    private static let replies = ["e7e5", "b8c6", "g8f6", "e2e4", "g1f3", "b1c3"].compactMap { ChessMove(uci: $0) }

    private let play: NearbyPlay
    private let side: Side
    /// Wie lange er nach seinem ersten Zug weg ist, einmal je Partie.
    private var absence: Duration?
    private var game = ChessGame()
    private var hasOfferedDraw = false
    /// Spielt nicht mit, damit das Bild stehen bleibt.
    private var isStill = false

    static func link(for invitation: NearbyInvitation, isHost: Bool, name: String, absence: Duration?, contact: DemoContact?) -> any NearbyLink {
        let ends = SimulatedNearbyLink.pair()
        if let contact {
            show(contact, NearbyGame(invitation: invitation, isHost: !isHost, partnerName: nil), name: name, own: isHost ? ends.host : ends.guest, other: isHost ? ends.guest : ends.host)
            return isHost ? ends.host : ends.guest
        }
        let seat = NearbyGame(invitation: invitation, isHost: !isHost, partnerName: nil)
        current = try? DemoPartner(seat, name: name, link: isHost ? ends.guest : ends.host, delay: isHost ? .seconds(3) : .seconds(8), absence: absence)
        return isHost ? ends.host : ends.guest
    }

    private static func show(_ contact: DemoContact, _ seat: NearbyGame, name: String, own: SimulatedNearbyLink, other: SimulatedNearbyLink) {
        current = nil
        switch contact {
        case .searching, .gathering, .sharing: return
        case .weak, .there, .conflict: return murmur(contact.claim, on: other)
        case .good, .away, .lost, .here, .waiting: break
        }
        current = try? DemoPartner(seat, name: name, link: other, delay: .zero, absence: nil)
        current?.isStill = true
        Task { [current] in
            // Erst müssen sich beide kennen. Auf langsamen Rechnern dauert das, und wer vorher trennt, wird noch gesucht.
            while current?.play.isConnected == false { try? await Task.sleep(for: .seconds(0.1)) }
            try? await Task.sleep(for: .seconds(0.5))
            if contact == .away { current?.play.disconnect() }
            if contact == .lost { own.isReachable = false }
        }
    }

    /// Lebenszeichen, aber nie eine Bestätigung: So bleibt die Verbindung schwach, statt abzureißen.
    private static func murmur(_ claim: [String]?, on link: SimulatedNearbyLink) {
        link.open()
        let moves = claim.flatMap { try? JSONEncoder().encode($0.compactMap { ChessMove(uci: $0) }) }.map { String(decoding: $0, as: UTF8.self) }
        let seat = moves == nil ? #"{"moves":0}"# : #"{"place":"guest","moves":1}"#
        let state = moves.map { #","claim":{"number":1,"moves":\#($0),"takebacks":0,"seat":\#(seat)}"# } ?? ""
        Task {
            // Bis die Verbindung steht, verschwindet, was man sendet.
            try? await Task.sleep(for: .seconds(0.5))
            link.send(Data(#"{"hello":{"version":1,"name":"Anna","seat":\#(seat)\#(state)}}"#.utf8))
            while (try? await Task.sleep(for: .seconds(1))) != nil { link.send(Data(#"{"ping":{}}"#.utf8)) }
        }
    }

    /// `delay`: bis er sich verbindet, lang genug für ein Bild davon. Wer beitritt, kommt über eine Adresse. Auf langsamen Rechnern sieht der Test erst nach Sekunden wieder hin.
    private init(_ seat: NearbyGame, name: String, link: SimulatedNearbyLink, delay: Duration, absence: Duration?) throws {
        play = try NearbyPlay(seat, ownName: name, link: link)
        side = seat.side
        self.absence = absence
        play.onSnapshot = { [weak self] snapshot in
            guard let self, let game = try? ChessGame(moves: snapshot.moves) else { return }
            self.game = game
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.act()
            }
        }
        Task { [play] in
            try? await Task.sleep(for: delay)
            play.connect()
        }
    }

    private func act() {
        guard play.isConnected, !isStill else { return }
        if play.offer != nil { return play.answer(true) }
        let own = game.moves.count { $0.side == side }
        if let absence, own == 1 { return leave(for: absence) }
        guard game.sideToMove == side else {
            if own == 3, !hasOfferedDraw {
                hasOfferedDraw = true
                play.ask(for: .draw)
            }
            return
        }
        guard let move = Self.replies.first(where: game.isLegal) ?? game.legalMoves.first, (try? game.play(move)) != nil else { return }
        play.send(move, ply: game.moves.count - 1)
        // Lädt der Mitspieler ein, meldet sich nach seinem eigenen Zug niemand mehr.
        Task {
            try? await Task.sleep(for: .seconds(1))
            act()
        }
    }

    private func leave(for duration: Duration) {
        absence = nil
        play.disconnect()
        Task { [play] in
            try? await Task.sleep(for: duration)
            play.connect()
        }
    }
}
#endif
