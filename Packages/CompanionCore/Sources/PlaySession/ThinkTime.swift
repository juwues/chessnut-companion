import ChessDomain
import EngineKit

/// Wie lange sich der Gegner mindestens Zeit lässt. Vom Nutzer wählbar.
public enum OpponentPace: String, Codable, Sendable, CaseIterable {
    case instant, natural, relaxed
}

extension OpponentChoice.Engine {
    /// Was zur Spielweise gehört: Maia wirkt auch im Tempo wie ein Mensch, Stockfish antwortet wie eine Maschine.
    public var usualPace: OpponentPace {
        switch self {
        case .maia: .natural
        case .stockfish: .instant
        }
    }
}

/// Bedenkzeit je Zug. Sie läuft neben der Suche der Engine her, verlängert sie also nur, wenn die schneller fertig ist.
public struct ThinkTime: Sendable, Equatable {
    /// Ohne jede Wartezeit, für Tests.
    public static let none = ThinkTime(pace: nil)

    private let pace: OpponentPace?
    private let engine: OpponentChoice.Engine?

    /// `engine`: die bevorzugte, für sie ist das Tempo eingestellt. Spielt in einer Partie die andere, gilt deren übliches.
    public init(pace: OpponentPace, for engine: OpponentChoice.Engine? = nil) { (self.pace, self.engine) = (pace, engine) }
    private init(pace: OpponentPace?) { (self.pace, engine) = (pace, nil) }

    func pace(of opponent: OpponentConfig?) -> OpponentPace? {
        guard pace != nil, let engine, let playing = opponent.map({ OpponentChoice($0).engine }), playing != engine else { return pace }
        return playing.usualPace
    }

    /// `remaining`: Restzeit des Gegners, wenn die Partie eine Bedenkzeit hat. Davon verwendet er höchstens ein Zwanzigstel aufs Warten.
    public func duration(for game: ChessGame, of opponent: OpponentConfig? = nil, remaining: Duration? = nil) -> Duration {
        var random = SystemRandomNumberGenerator()
        let wanted = duration(for: game, of: opponent, using: &random)
        return remaining.map { min(wanted, $0 / 20) } ?? wanted
    }

    func duration(for game: ChessGame, of opponent: OpponentConfig? = nil, using random: inout some RandomNumberGenerator) -> Duration {
        switch pace(of: opponent) {
        case nil: .zero
        // Noch schneller überholt die Antwort am Brett die Hand des Nutzers.
        case .instant: .milliseconds(700)
        case .natural: .seconds(naturalSeconds(for: game, using: &random))
        case .relaxed: .seconds(2 * naturalSeconds(for: game, using: &random))
        }
    }

    private func naturalSeconds(for game: ChessGame, using random: inout some RandomNumberGenerator) -> Double {
        let moves = game.legalMoves
        let canRecapture = game.lastMove.map { last in last.isCapture && moves.contains { $0.to == last.move.to } } ?? false
        if moves.count == 1 || canRecapture { return .random(in: 1.0...1.7, using: &random) }
        // Eröffnungszüge kennt man auswendig.
        if game.moves.count < 8, game.startFEN == ChessGame.standardFEN { return .random(in: 1.0...2.2, using: &random) }
        let seconds = Double.random(in: 1.5...3.4, using: &random)
        // Ab und zu grübelt jeder.
        return Int.random(in: 0..<8, using: &random) == 0 ? seconds * 1.6 : seconds
    }
}
