import ChessDomain
import EngineKit
import Foundation
import Testing

private func square(_ name: String) -> Int { Square(name)!.index }
private func move(_ uci: String) -> ChessMove { ChessMove(uci: uci)! }

/// Liefert feste Logits und merkt sich die Aufrufe.
private actor FakeInference: MaiaInference {
    var calls: [(eloSelf: Float, eloOpponent: Float)] = []
    let logits: [Float]
    init(favoring indices: [Int: Float] = [:]) {
        var logits = [Float](repeating: 0, count: 4352)
        for (index, value) in indices { logits[index] = value }
        self.logits = logits
    }
    func run(tokens: [Float], eloSelf: Float, eloOpponent: Float) async throws -> MaiaOutput {
        calls.append((eloSelf, eloOpponent))
        return MaiaOutput(policy: logits, value: [0, 0, 0])
    }
}

private actor Loader {
    var loaded: [MaiaModel] = []
    let inference: FakeInference
    init(_ inference: FakeInference) { self.inference = inference }
    func load(_ model: MaiaModel) -> FakeInference {
        loaded.append(model)
        return inference
    }
}

private struct Fixed: RandomNumberGenerator {
    var value: UInt64
    func next() -> UInt64 { value }
}

@Suite struct MaiaEncodingTests {
    @Test func startTokens() {
        let tokens = MaiaEncoding.tokens(placement: .start, sideToMove: .white)
        #expect(tokens.count == 768)
        #expect(tokens.reduce(0, +) == 32)
        #expect(tokens[square("a2") * 12 + 0] == 1)
        #expect(tokens[square("b1") * 12 + 1] == 1)
        #expect(tokens[square("e1") * 12 + 5] == 1)
        #expect(tokens[square("e8") * 12 + 11] == 1)
    }

    @Test func blackIsMirroredByRanks() {
        let tokens = MaiaEncoding.tokens(placement: Placement(fen: "4k3/8/8/8/8/8/8/3QK3")!, sideToMove: .black)
        #expect(tokens[square("e1") * 12 + 5] == 1)
        #expect(tokens[square("d8") * 12 + 10] == 1)
    }

    @Test func moveIndices() {
        #expect(MaiaEncoding.moveIndex(move("e2e4"), side: .white) == 12 * 64 + 28)
        #expect(MaiaEncoding.moveIndex(move("e7e5"), side: .black) == 12 * 64 + 28)
        #expect(MaiaEncoding.moveIndex(move("a7a8q"), side: .white) == 4096)
        #expect(MaiaEncoding.moveIndex(move("h2g1n"), side: .black) == 4096 + 7 * 32 + 6 * 4 + 3)
        #expect(MaiaEncoding.moveIndex(move("h7h8n"), side: .white) == 4351)
        #expect(MaiaEncoding.moveIndex(move("a2a1q"), side: .white) == nil)
    }

    @Test func softmaxOverLegalMovesOnly() throws {
        var logits = [Float](repeating: 0, count: 4352)
        logits[12 * 64 + 28] = log(3)
        logits[0] = 100
        let result = try MaiaEncoding.probabilities(logits: logits, moves: [move("e2e4"), move("d2d4")], side: .white)
        #expect(abs(result[move("e2e4")]! - 0.75) < 1e-6)
        #expect(abs(result[move("d2d4")]! - 0.25) < 1e-6)
        #expect(throws: EngineError.self) { try MaiaEncoding.probabilities(logits: [1], moves: [], side: .white) }
    }
}

@Suite struct MaiaSamplerTests {
    private let base = [move("e2e4"): 0.6, move("d2d4"): 0.3, move("c2c4"): 0.1]

    @Test func topPIncludesCrossingMove() {
        #expect(Set(MaiaSampler.distribution(base, temperature: 1, topP: 0.7).map(\.move)) == [move("e2e4"), move("d2d4")])
        #expect(MaiaSampler.distribution(base, temperature: 1, topP: 0.0001).map(\.move) == [move("e2e4")])
        #expect(MaiaSampler.distribution(base, temperature: 1, topP: 1).count == 3)
    }

    @Test func temperatureSharpens() {
        let sharp = MaiaSampler.distribution(base, temperature: 0.5, topP: 1)
        #expect(abs(sharp[0].probability - 36.0 / 46.0) < 1e-9)
        #expect(MaiaSampler.distribution(base, temperature: 0, topP: 1).map(\.move) == [move("e2e4")])
    }

    @Test func drawUsesGenerator() {
        var low = Fixed(value: 0), high = Fixed(value: .max)
        #expect(MaiaSampler.sample(base, temperature: 1, topP: 1, using: &low) == move("e2e4"))
        #expect(MaiaSampler.sample(base, temperature: 1, topP: 1, using: &high) == move("c2c4"))
        #expect(MaiaSampler.sample([:], temperature: 1, topP: 1, using: &low) == nil)
    }
}

@Suite struct MaiaServiceTests {
    @Test func cachesModelAndPassesElo() async throws {
        let inference = FakeInference(favoring: [12 * 64 + 28: 20])
        let loader = Loader(inference)
        let service = MaiaService(loader: { await loader.load($0) })
        let first = try await service.move(for: EnginePosition(), opponent: .maia(.medium, elo: 1500))
        _ = try await service.move(for: EnginePosition(), opponent: .maia(.medium, elo: 5000))
        #expect(first == move("e2e4"))
        #expect(await loader.loaded == [.medium])
        #expect(await inference.calls.map(\.eloSelf) == [1500, 2600])
        #expect(await inference.calls.map(\.eloOpponent) == [1500, 2600])
        let probabilities = try await service.probabilities(for: EnginePosition(), elo: 1100)
        #expect(probabilities.count == 20)
        #expect(await loader.loaded == [.medium, .small])
    }

    @Test func temperatureDropsAfterTenPlies() async throws {
        // Zwei Züge 2:1; mit Zufallswert 0,7 nur bei Temperatur 1 noch der zweite (2/3), bei 0,6 schon der erste (0,76).
        let inference = FakeInference(favoring: [12 * 64 + 28: 30 + log(2), 11 * 64 + 27: 30])
        let draw = Fixed(value: UInt64(0.7 * 9_007_199_254_740_992) << 11)
        let service = MaiaService(random: draw, loader: { _ in inference })
        #expect(try await service.move(for: EnginePosition(), opponent: .maia(.small, elo: 1500)) == move("d2d4"))
        let late = EnginePosition(startFEN: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 6")
        #expect(try await service.move(for: late, opponent: .maia(.small, elo: 1500)) == move("e2e4"))
    }

    @Test func errors() async {
        let service = MaiaService(loader: { _ in throw EngineError.notAvailable("fehlt") })
        await #expect(throws: EngineError.notAvailable("fehlt")) {
            try await service.move(for: EnginePosition(), opponent: .maia(.large, elo: 1500))
        }
        await #expect(throws: EngineError.noLegalMove) {
            try await service.move(for: EnginePosition(startFEN: "7k/5K2/6Q1/8/8/8/8/8 b - - 0 1"),
                                   opponent: .maia(.small, elo: 1500))
        }
    }

    @Test func router() async throws {
        let router = OpponentRouter(
            stockfish: StockfishService(transport: FakeTransport([.lines(["bestmove a2a3"])]), thinkTime: { _ in 1 }),
            maia: MaiaService(loader: { _ in FakeInference(favoring: [12 * 64 + 28: 20]) }))
        #expect(try await router.move(for: EnginePosition(), opponent: .stockfish(elo: nil)) == move("a2a3"))
        #expect(try await router.move(for: EnginePosition(), opponent: .maia(.small, elo: 1500)) == move("e2e4"))
    }

    @Test func assetCatalog() {
        #expect(EngineAssets.stockfishNetwork.byteSize == 138_360_528)
        #expect(EngineAssets.stockfishNetwork.url.absoluteString == "https://tests.stockfishchess.org/api/nn/nn-f12a5c2e781c.nnue")
        #expect(EngineAssets.maia(.large).fileName == "maia3-79m.fp16.onnx")
        #expect(EngineAssets.all.count == 4)
    }
}
