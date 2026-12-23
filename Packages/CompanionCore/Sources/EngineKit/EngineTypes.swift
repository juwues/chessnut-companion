import ChessDomain

/// Bewertung aus Sicht der Seite am Zug, wie UCI sie liefert.
public enum Score: Hashable, Sendable, Codable {
    case centipawns(Int)
    /// Positiv: Seite am Zug setzt matt. Negativ: sie wird matt gesetzt. 0: sie ist matt.
    case mate(Int)

    public var negated: Score {
        switch self {
        case .centipawns(let value): .centipawns(-value)
        case .mate(let value): .mate(-value)
        }
    }
}

public struct EngineLine: Hashable, Sendable, Codable {
    public var score: Score
    /// Hauptvariante in UCI-Zügen.
    public var pv: [String]
    public var depth: Int

    public init(score: Score, pv: [String], depth: Int) {
        self.score = score
        self.pv = pv
        self.depth = depth
    }
}

/// Ergebnis einer Stellungsanalyse; `lines[0]` ist die beste Variante.
public struct PositionEvaluation: Hashable, Sendable, Codable {
    public var lines: [EngineLine]
    public init(lines: [EngineLine]) { self.lines = lines }
    public var best: EngineLine? { lines.first }
}

public struct SearchLimit: Hashable, Sendable {
    public var depth: Int?
    public var moveTimeMilliseconds: Int?
    public var nodes: Int?
    public init(depth: Int? = nil, moveTimeMilliseconds: Int? = nil, nodes: Int? = nil) {
        self.depth = depth
        self.moveTimeMilliseconds = moveTimeMilliseconds
        self.nodes = nodes
    }
}

/// Stellung samt Vorgeschichte, damit Engines Wiederholungen erkennen.
public struct EnginePosition: Hashable, Sendable {
    public var startFEN: String
    public var moves: [String]
    public init(startFEN: String = ChessGame.standardFEN, moves: [String] = []) {
        self.startFEN = startFEN
        self.moves = moves
    }

    public init(_ game: ChessGame) { self.init(startFEN: game.startFEN, moves: game.uciMoves) }
}

public enum MaiaModel: String, Codable, Sendable, CaseIterable, Hashable {
    case small = "5m", medium = "23m", large = "79m"
}

/// Gegnerwahl des Nutzers.
public enum OpponentConfig: Hashable, Sendable, Codable {
    /// `elo` 1320...3190; `nil` heißt volle Stärke.
    case stockfish(elo: Int?)
    /// `elo` 600...2600 (Lichess-Skala).
    case maia(MaiaModel, elo: Int)
}

public enum EngineError: Error, Equatable, Sendable {
    case notAvailable(String)
    case failed(String)
    case noLegalMove
}

/// Wählt Züge für den Gegner.
public protocol MoveProvider: Sendable {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove
}

/// Neutrale Analyse in voller Stärke, unabhängig von der Gegnerstärke.
public protocol PositionAnalyzer: Sendable {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation
}

/// Wahrscheinlichkeit, dass ein Mensch dieser Stärke einen Zug spielt.
public protocol HumanMovePredictor: Sendable {
    func probabilities(for position: EnginePosition, elo: Int) async throws -> [ChessMove: Double]
}
