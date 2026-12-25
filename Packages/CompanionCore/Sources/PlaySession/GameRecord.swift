import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation

extension OpponentConfig {
    /// Name für PGN und Lichess. In der App steht `title`, die Engine nur in den Details.
    public var displayName: String {
        switch self {
        case .stockfish(let elo?): "Stockfish \(elo)"
        case .stockfish(nil): "Stockfish"
        case .maia(_, let elo): "Maia \(elo)"
        }
    }

    /// Richtwert, um Erklärungen auf das Niveau des Nutzers zuzuschneiden.
    public var referenceElo: Int {
        switch self {
        case .stockfish(let elo): min(elo ?? 2600, 2600)
        case .maia(_, let elo): elo
        }
    }
}

/// Gespeicherte Partie, laufend oder beendet.
public struct GameRecord: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    /// Zeitpunkt des letzten Zugs. Fehlt bei Partien aus älteren Fassungen.
    public var lastMoveAt: Date?
    public var opponent: OpponentConfig
    public var playerSide: Side
    public var startFEN: String
    public var moves: [ChessMove]
    public var outcome: GameOutcome?
    /// Fehlt bei Partien aus älteren Fassungen.
    public var clock: GameClock?
    public var review: GameReview?
    public var report: CoachReport?
    public var lichessURL: URL?

    public init(id: UUID = UUID(), startedAt: Date = Date(), opponent: OpponentConfig, playerSide: Side,
                startFEN: String = ChessGame.standardFEN, moves: [ChessMove] = [], outcome: GameOutcome? = nil,
                timeControl: TimeControl? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.opponent = opponent
        self.playerSide = playerSide
        self.startFEN = startFEN
        self.moves = moves
        self.outcome = outcome
        clock = GameClock(control: timeControl)
    }

    public var isFinished: Bool { outcome != nil }
    /// Angefangen, aber nicht zu Ende gespielt.
    public var isInterrupted: Bool { !isFinished && !moves.isEmpty }
    public var lastPlayedAt: Date { lastMoveAt ?? startedAt }

    public func game() throws -> ChessGame {
        var game = try ChessGame(startFEN: startFEN, moves: moves)
        game.restore(outcome: outcome)
        return game
    }

    public func pgn(playerName: String) throws -> String {
        let names = playerSide == .white ? (playerName, opponent.displayName) : (opponent.displayName, playerName)
        let date = startedAt.formatted(.iso8601.year().month().day().dateSeparator(.dash)).replacingOccurrences(of: "-", with: ".")
        var tags = [
            ("Event", "Übungspartie"), ("Site", "Chessnut Go"), ("Date", date), ("Round", "-"),
            ("White", names.0), ("Black", names.1),
        ]
        if let control = clock?.control { tags.append(("TimeControl", control.pgn)) }
        if [.win(.white, .timeout), .win(.black, .timeout), .draw(.timeout)].contains(outcome) { tags.append(("Termination", "time forfeit")) }
        return try PGN.write(game(), tags: tags)
    }
}

extension Collection<GameRecord> {
    /// Alles, was in der Partieliste steht, zuletzt gespielte zuerst.
    public var played: [GameRecord] {
        filter { $0.isFinished || $0.isInterrupted }.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    /// Lädt zum Weiterspielen ein, solange danach keine andere Partie gespielt wurde.
    public var current: GameRecord? { played.first.flatMap { $0.isInterrupted ? $0 : nil } }
}
