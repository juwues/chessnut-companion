import ChessDomain
import EngineKit
import Foundation
import Observation
import PlaySession
import SwiftUI

enum SideChoice: String, CaseIterable, Codable {
    /// Von Partie zu Partie getauscht, damit sich die Frage meist gar nicht stellt.
    case alternating
    case white, black, random

    /// Bei Lichess lost der Server, einen Wechsel kennt er nicht.
    static let online: [SideChoice] = [.random, .white, .black]

    var title: String {
        switch self {
        case .alternating: "Im Wechsel"
        case .white: "Weiß"
        case .random: "Zufall"
        case .black: "Schwarz"
        }
    }

    /// `next`: wer beim Wechsel an der Reihe ist. `nil`, solange noch gelost wird.
    func fixed(next: Side? = nil) -> Side? {
        switch self {
        case .alternating: next
        case .white: .white
        case .black: .black
        case .random: nil
        }
    }
}

enum OnlineWay: String, Codable { case seek, link, name }

enum Appearance: String, CaseIterable, Codable {
    case dark, light, system

    var title: String {
        switch self {
        case .dark: "Dunkel"
        case .light: "Hell"
        case .system: "Wie System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

/// Einstellungen des Nutzers. Zugangsdaten liegen nicht hier, sondern in der Keychain.
@MainActor @Observable
final class AppSettings {
    /// Bevorzugte Engine samt Maia-Modell, dazu die zuletzt gespielte Stärke.
    var opponentChoice: OpponentChoice { didSet { store(opponentChoice, "game.opponentChoice") } }
    var opponent: OpponentConfig {
        get { opponentChoice.config }
        set { opponentChoice = OpponentChoice(newValue) }
    }
    /// Wie du online zuletzt zu deinem Gegner gekommen bist.
    var onlineWay: OnlineWay { didSet { store(onlineWay, "online.way") } }
    /// Zuletzt herausgefordert.
    var friendName: String { didSet { store(friendName, "online.friend") } }
    /// Farbe gegen einen Freund, bei der Suche lost Lichess immer.
    var onlineSide: SideChoice { didSet { store(onlineSide, "online.side") } }
    /// Online gibt es immer eine Bedenkzeit, deshalb getrennt von `timeControl`.
    var onlineTimeControl: TimeControl { didSet { store(onlineTimeControl, "online.timeControl") } }
    var playsRated: Bool { didSet { store(playsRated, "online.rated") } }
    /// Farbe gegen den Computer.
    var side: SideChoice { didSet { store(side, "game.side") } }
    /// Zu zweit am selben Brett: dein Name, der deines Mitspielers und deine Farbe.
    var ownName: String { didSet { store(ownName, "two.ownName") } }
    var partnerName: String { didSet { store(partnerName, "two.partnerName") } }
    var sideForTwo: Side { didSet { store(sideForTwo, "two.side") } }
    var opponentPace: OpponentPace { didSet { store(opponentPace, "game.pace") } }
    /// Schachuhr für neue Partien, `nil` ohne Limit.
    var timeControl: TimeControl? { didSet { store(timeControl, "game.timeControl") } }
    var showsLegalTargets: Bool { didSet { store(showsLegalTargets, "board.legalTargets") } }
    /// Auswertung springt von Highlight zu Highlight statt von Zug zu Zug.
    var highlightsOnly: Bool { didSet { store(highlightsOnly, "review.highlightsOnly") } }
    var blinksOpponentMove: Bool { didSet { store(blinksOpponentMove, "board.blink") } }
    var playsBoardTones: Bool { didSet { store(playsBoardTones, "board.tones") } }
    /// Gegnerzüge und Coach, solange ein Brett verbunden ist.
    var readsAloud: Bool { didSet { store(readsAloud, "board.readAloud") } }
    /// Partien, die nach dem Laden auf dem Brett geblieben sind.
    var keptOnBoard: Int { didSet { store(keptOnBoard, "board.keptGames") } }
    var remembersBoard: Bool { didSet { store(remembersBoard, "board.remember") } }
    var uploadsToLichess: Bool { didSet { store(uploadsToLichess, "lichess.upload") } }
    var lichessName: String? { didSet { store(lichessName, "lichess.name") } }
    var appearance: Appearance { didSet { store(appearance, "app.appearance") } }
    /// Meldet sich nach schwachen Zügen von selbst.
    var liveCoach: Bool { didSet { store(liveCoach, "coach.live") } }
    /// Zu zweit getrennt und anfangs aus: Dort liest der andere mit.
    var coachForTwo: CoachAudience { didSet { store(coachForTwo, "coach.two") } }
    var hasSeenIntro: Bool { didSet { store(hasSeenIntro, "app.introSeen") } }
    /// Der Hinweis auf die große Uhr kommt nur in der ersten Partie mit Bedenkzeit.
    var hasSeenClockHint: Bool { didSet { store(hasSeenClockHint, "app.clockHintSeen") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func read<T: Decodable>(_ key: String, _ fallback: T) -> T {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        // Vorgabe für Gelegenheitsspieler, passt zu „Ab und zu“ in der Einführung. Früher lag hier nur der letzte Gegner. Daraus gilt die Stärke weiter, eine Vorliebe für Stockfish war das nicht.
        var earlier = OpponentChoice(read("game.opponent", .maia(.small, elo: 1200)))
        earlier.engine = .maia
        opponentChoice = read("game.opponentChoice", earlier)
        // Früher gab es nur die Suche und Namen.
        onlineWay = read("online.way", read("online.strangers", false) ? .seek : .name)
        friendName = read("online.friend", "")
        onlineSide = read("online.side", .random)
        onlineTimeControl = read("online.timeControl", .onlineStandard)
        playsRated = read("online.rated", false)
        side = read("game.side", .alternating)
        ownName = read("two.ownName", "")
        partnerName = read("two.partnerName", "")
        sideForTwo = read("two.side", .white)
        opponentPace = read("game.pace", .natural)
        timeControl = read("game.timeControl", nil)
        showsLegalTargets = read("board.legalTargets", false)
        highlightsOnly = read("review.highlightsOnly", true)
        blinksOpponentMove = read("board.blink", false)
        playsBoardTones = read("board.tones", false)
        readsAloud = read("board.readAloud", false)
        keptOnBoard = read("board.keptGames", 0)
        remembersBoard = read("board.remember", false)
        uploadsToLichess = read("lichess.upload", true)
        lichessName = read("lichess.name", nil)
        appearance = read("app.appearance", .dark)
        liveCoach = read("coach.live", true)
        // Früher gab es nur an und aus.
        coachForTwo = read("coach.two", read("coach.live.two", false) ? .both : .nobody)
        hasSeenIntro = read("app.introSeen", false)
        hasSeenClockHint = read("app.clockHintSeen", false)
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
