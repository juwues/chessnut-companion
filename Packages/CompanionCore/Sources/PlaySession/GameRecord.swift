import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation

extension OpponentConfig {
    public var displayName: String {
        switch self {
        case .stockfish(let elo?): "Stockfish \(elo)"
        case .stockfish(nil): "Stockfish"
        case .maia(_, let elo): "Maia \(elo)"
        }
    }

    /// Ohne Stärke, für ganze Sätze.
    public var engineName: String {
        switch self {
        case .stockfish: "Stockfish"
        case .maia: "Maia"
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
    public var opponent: OpponentConfig
    public var playerSide: Side
    public var startFEN: String
    public var moves: [ChessMove]
    public var outcome: GameOutcome?
    public var review: GameReview?
    public var report: CoachReport?
    public var lichessURL: URL?

    public init(id: UUID = UUID(), startedAt: Date = Date(), opponent: OpponentConfig, playerSide: Side,
                startFEN: String = ChessGame.standardFEN, moves: [ChessMove] = [], outcome: GameOutcome? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.opponent = opponent
        self.playerSide = playerSide
        self.startFEN = startFEN
        self.moves = moves
        self.outcome = outcome
    }

    public var isFinished: Bool { outcome != nil }

    public func game() throws -> ChessGame {
        var game = try ChessGame(startFEN: startFEN, moves: moves)
        game.restore(outcome: outcome)
        return game
    }

    public func pgn(playerName: String) throws -> String {
        let names = playerSide == .white ? (playerName, opponent.displayName) : (opponent.displayName, playerName)
        let date = startedAt.formatted(.iso8601.year().month().day().dateSeparator(.dash)).replacingOccurrences(of: "-", with: ".")
        return try PGN.write(game(), tags: [
            ("Event", "Übungspartie"), ("Site", "Chessnut Go"), ("Date", date), ("Round", "-"),
            ("White", names.0), ("Black", names.1),
        ])
    }
}
