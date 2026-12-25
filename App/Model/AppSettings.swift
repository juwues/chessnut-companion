import ChessDomain
import Coach
import EngineKit
import Foundation
import Observation
import PlaySession
import SwiftUI

enum SideChoice: String, CaseIterable, Codable {
    case white, random, black

    var title: String {
        switch self {
        case .white: "Weiß"
        case .random: "Zufall"
        case .black: "Schwarz"
        }
    }

    func resolve() -> Side {
        switch self {
        case .white: .white
        case .black: .black
        case .random: Bool.random() ? .white : .black
        }
    }
}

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
    nonisolated static let claudeModelKey = "coach.model"

    var opponent: OpponentConfig { didSet { store(opponent, "game.opponent") } }
    var side: SideChoice { didSet { store(side, "game.side") } }
    var opponentPace: OpponentPace { didSet { store(opponentPace, "game.pace") } }
    /// Schachuhr für neue Partien, `nil` ohne Limit.
    var timeControl: TimeControl? { didSet { store(timeControl, "game.timeControl") } }
    var showsLegalTargets: Bool { didSet { store(showsLegalTargets, "board.legalTargets") } }
    /// Auswertung springt von Highlight zu Highlight statt von Zug zu Zug.
    var highlightsOnly: Bool { didSet { store(highlightsOnly, "review.highlightsOnly") } }
    var blinksOpponentMove: Bool { didSet { store(blinksOpponentMove, "board.blink") } }
    var playsBoardTones: Bool { didSet { store(playsBoardTones, "board.tones") } }
    var remembersBoard: Bool { didSet { store(remembersBoard, "board.remember") } }
    var uploadsToLichess: Bool { didSet { store(uploadsToLichess, "lichess.upload") } }
    var lichessName: String? { didSet { store(lichessName, "lichess.name") } }
    var appearance: Appearance { didSet { store(appearance, "app.appearance") } }
    /// Meldet sich nach schwachen Zügen von selbst.
    var liveCoach: Bool { didSet { store(liveCoach, "coach.live") } }
    var hasSeenIntro: Bool { didSet { store(hasSeenIntro, "app.introSeen") } }
    var claudeModel: ClaudeModel { didSet { defaults.set(claudeModel.rawValue, forKey: Self.claudeModelKey) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func read<T: Decodable>(_ key: String, _ fallback: T) -> T {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        opponent = read("game.opponent", .maia(.small, elo: 1500))
        side = read("game.side", .white)
        opponentPace = read("game.pace", .natural)
        timeControl = read("game.timeControl", nil)
        showsLegalTargets = read("board.legalTargets", false)
        highlightsOnly = read("review.highlightsOnly", true)
        blinksOpponentMove = read("board.blink", false)
        playsBoardTones = read("board.tones", false)
        remembersBoard = read("board.remember", false)
        uploadsToLichess = read("lichess.upload", true)
        lichessName = read("lichess.name", nil)
        appearance = read("app.appearance", .dark)
        liveCoach = read("coach.live", true)
        hasSeenIntro = read("app.introSeen", false)
        claudeModel = Self.claudeModel(in: defaults)
    }

    nonisolated static func claudeModel(in defaults: UserDefaults) -> ClaudeModel {
        ClaudeModel(stored: defaults.string(forKey: claudeModelKey))
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
