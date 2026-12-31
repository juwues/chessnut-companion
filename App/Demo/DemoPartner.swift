#if DEBUG
import ChessDomain
import Foundation
import PlaySession

/// Wie es um die Verbindung zum zweiten iPhone steht, für Bilder davon.
enum DemoContact: String {
    case good = "verbunden", weak = "schwach", away = "weg", lost = "verloren", searching = "gesucht"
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

    static func link(for invitation: NearbyInvitation, isHost: Bool, absence: Duration?, contact: DemoContact?) -> any NearbyLink {
        let ends = SimulatedNearbyLink.pair()
        if let contact {
            show(contact, NearbyGame(invitation: invitation, isHost: !isHost, partnerName: nil), own: isHost ? ends.host : ends.guest, other: isHost ? ends.guest : ends.host)
            return isHost ? ends.host : ends.guest
        }
        let seat = NearbyGame(invitation: invitation, isHost: !isHost, partnerName: nil)
        current = try? DemoPartner(seat, link: isHost ? ends.guest : ends.host, delay: isHost ? .seconds(3) : .seconds(8), absence: absence)
        return isHost ? ends.host : ends.guest
    }

    private static func show(_ contact: DemoContact, _ seat: NearbyGame, own: SimulatedNearbyLink, other: SimulatedNearbyLink) {
        current = nil
        switch contact {
        case .searching: return
        case .weak: return murmur(on: other)
        case .good, .away, .lost: break
        }
        current = try? DemoPartner(seat, link: other, delay: .zero, absence: nil)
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
    private static func murmur(on link: SimulatedNearbyLink) {
        link.open()
        Task {
            // Bis die Verbindung steht, verschwindet, was man sendet.
            try? await Task.sleep(for: .seconds(0.5))
            link.send(Data(#"{"hello":{"version":1,"name":"Anna"}}"#.utf8))
            while (try? await Task.sleep(for: .seconds(1))) != nil { link.send(Data(#"{"ping":{}}"#.utf8)) }
        }
    }

    /// `delay`: bis er sich verbindet, lang genug für ein Bild davon. Wer beitritt, kommt über eine Adresse. Auf langsamen Rechnern sieht der Test erst nach Sekunden wieder hin.
    private init(_ seat: NearbyGame, link: SimulatedNearbyLink, delay: Duration, absence: Duration?) throws {
        play = try NearbyPlay(seat, ownName: "Anna", link: link)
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
