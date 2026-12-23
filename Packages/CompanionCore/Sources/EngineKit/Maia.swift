// SPDX-License-Identifier: AGPL-3.0-only
// Kodierung nach CSSLab Maia-3 und Trickfest/MaiaEmbedded (siehe THIRD_PARTY.md).
import ChessDomain
import Foundation

public struct MaiaOutput: Sendable {
    /// 4352 Zug-Logits.
    public var policy: [Float]
    /// Verlust/Remis/Gewinn aus Sicht der Seite am Zug, als Logits.
    public var value: [Float]

    public init(policy: [Float], value: [Float]) {
        self.policy = policy
        self.value = value
    }
}

public protocol MaiaInference: Sendable {
    /// `tokens`: 64 × 12, feldweise.
    func run(tokens: [Float], eloSelf: Float, eloOpponent: Float) async throws -> MaiaOutput
}

public enum MaiaEncoding {
    public static let channels = 12
    public static let moveCount = 4352

    /// Die Seite am Zug spielt immer „nach oben“: bei Schwarz werden die Reihen gespiegelt.
    public static func tokens(placement: Placement, sideToMove: Side) -> [Float] {
        let kinds: [PieceKind] = [.pawn, .knight, .bishop, .rook, .queen, .king]
        var tokens = [Float](repeating: 0, count: 64 * channels)
        for (square, piece) in placement.pieces {
            guard let kind = kinds.firstIndex(of: piece.kind) else { continue }
            let index = sideToMove == .black ? square.index ^ 56 : square.index
            tokens[index * channels + kind + (piece.side == sideToMove ? 0 : 6)] = 1
        }
        return tokens
    }

    /// `nil`, wenn eine Umwandlung nicht von der vorletzten auf die letzte Reihe geht.
    public static func moveIndex(_ move: ChessMove, side: Side) -> Int? {
        let flip = side == .black ? 56 : 0
        let from = move.from.index ^ flip
        let to = move.to.index ^ flip
        guard let promotion = move.promotion else { return from * 64 + to }
        guard from / 8 == 6, to / 8 == 7,
              let kind = [PieceKind.queen, .rook, .bishop, .knight].firstIndex(of: promotion)
        else { return nil }
        return 4096 + move.from.file * 32 + move.to.file * 4 + kind
    }

    /// Softmax nur über die übergebenen (legalen) Züge.
    public static func probabilities(logits: [Float], moves: [ChessMove], side: Side) throws -> [ChessMove: Double] {
        guard logits.count == moveCount else { throw EngineError.failed("Unerwartete Modellausgabe") }
        let values = try moves.map { move -> Float in
            guard let index = moveIndex(move, side: side), logits[index].isFinite else {
                throw EngineError.failed("Unerwartete Modellausgabe")
            }
            return logits[index]
        }
        guard let maximum = values.max() else { return [:] }
        let weights = values.map { exp(Double($0 - maximum)) }
        let total = weights.reduce(0, +)
        return Dictionary(uniqueKeysWithValues: zip(moves, weights.map { $0 / total }))
    }
}

public enum MaiaSampler {
    /// Nach Temperatur und Top-P übrige Züge, der wahrscheinlichste zuerst. Der Zug, mit dem
    /// die Summe `topP` überschreitet, bleibt dabei.
    public static func distribution(
        _ probabilities: [ChessMove: Double], temperature: Double, topP: Double
    ) -> [(move: ChessMove, probability: Double)] {
        let ranked = probabilities.filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key.uci < $1.key.uci : $0.value > $1.value }
        guard let top = ranked.first else { return [] }
        guard temperature > 0 else { return [(top.key, 1)] }
        let weights = ranked.map { exp(log($0.value / top.value) / temperature) }
        let total = weights.reduce(0, +)
        var kept: [(move: ChessMove, probability: Double)] = []
        var cumulative = 0.0
        for (entry, weight) in zip(ranked, weights) {
            kept.append((entry.key, weight / total))
            cumulative += weight / total
            if cumulative >= topP { break }
        }
        return kept.map { ($0.move, $0.probability / cumulative) }
    }

    public static func sample(
        _ probabilities: [ChessMove: Double], temperature: Double, topP: Double,
        using generator: inout some RandomNumberGenerator
    ) -> ChessMove? {
        let candidates = distribution(probabilities, temperature: temperature, topP: topP)
        // 53 Zufallsbits, gleichverteilt in [0, 1).
        var draw = Double(generator.next() >> 11) * 0x1p-53
        for candidate in candidates {
            draw -= candidate.probability
            if draw < 0 { return candidate.move }
        }
        return candidates.last?.move
    }
}

/// `any RandomNumberGenerator & Sendable` erfüllt das Protokoll nicht selbst.
private struct AnyRandomGenerator: RandomNumberGenerator, Sendable {
    var base: any RandomNumberGenerator & Sendable
    mutating func next() -> UInt64 { base.next() }
}

/// Menschlich ziehender Gegner. Hält höchstens ein geladenes Modell.
public actor MaiaService: MoveProvider, HumanMovePredictor {
    public typealias Loader = @Sendable (MaiaModel) async throws -> any MaiaInference

    private let predictionModel: MaiaModel
    private let loader: Loader
    private var random: AnyRandomGenerator
    private var cached: (model: MaiaModel, task: Task<any MaiaInference, any Error>)?

    public init(
        defaultModel: MaiaModel = .small,
        random: any RandomNumberGenerator & Sendable = SystemRandomNumberGenerator(),
        loader: @escaping Loader
    ) {
        predictionModel = defaultModel
        self.random = AnyRandomGenerator(base: random)
        self.loader = loader
    }

    public func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        guard case .maia(let model, let elo) = opponent else { throw EngineError.notAvailable("Kein Maia-Gegner") }
        let game = try position.game()
        guard !game.legalMoves.isEmpty else { throw EngineError.noLegalMove }
        let probabilities = try await predict(game, model: model, elo: elo)
        // Halbzug der Partie aus der FEN-Zugnummer, damit auch übernommene Stellungen stimmen.
        let number = Int(game.fen.split(separator: " ").last ?? "1") ?? 1
        let ply = (number - 1) * 2 + (game.sideToMove == .black ? 1 : 0)
        guard let move = MaiaSampler.sample(probabilities, temperature: ply < 10 ? 1 : 0.6, topP: 0.95, using: &random)
        else { throw EngineError.noLegalMove }
        return move
    }

    public func probabilities(for position: EnginePosition, elo: Int) async throws -> [ChessMove: Double] {
        let game = try position.game()
        guard !game.legalMoves.isEmpty else { return [:] }
        return try await predict(game, model: predictionModel, elo: elo)
    }

    private func predict(_ game: ChessGame, model: MaiaModel, elo: Int) async throws -> [ChessMove: Double] {
        let inference = try await load(model)
        try Task.checkCancellation()
        let rating = Float(min(max(elo, 600), 2600))
        let output = try await inference.run(
            tokens: MaiaEncoding.tokens(placement: game.placement, sideToMove: game.sideToMove),
            eloSelf: rating, eloOpponent: rating)
        try Task.checkCancellation()
        return try MaiaEncoding.probabilities(logits: output.policy, moves: game.legalMoves, side: game.sideToMove)
    }

    private func load(_ model: MaiaModel) async throws -> any MaiaInference {
        let task: Task<any MaiaInference, any Error>
        if let cached, cached.model == model {
            task = cached.task
        } else {
            task = Task { [loader] in try await loader(model) }
            cached = (model, task)
        }
        do {
            return try await task.value
        } catch {
            if cached?.task == task { cached = nil }
            throw error
        }
    }
}

/// Leitet die Gegnerwahl an die passende Engine weiter.
public struct OpponentRouter: MoveProvider {
    private let stockfish: any MoveProvider
    private let maia: any MoveProvider

    public init(stockfish: any MoveProvider, maia: any MoveProvider) {
        self.stockfish = stockfish
        self.maia = maia
    }

    public func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        switch opponent {
        case .stockfish: try await stockfish.move(for: position, opponent: opponent)
        case .maia: try await maia.move(for: position, opponent: opponent)
        }
    }
}
