import ChessDomain
import EngineAdapters
import EngineKit
import Foundation
import Testing

/// Verzeichnis aus `ENGINE_ASSETS` (siehe scripts/fetch-engines.sh); fehlt eine Datei, wird übersprungen.
private func asset(_ asset: EngineAsset) -> URL? {
    guard let directory = ProcessInfo.processInfo.environment["ENGINE_ASSETS"] else { return nil }
    let url = URL(fileURLWithPath: directory).appending(path: asset.fileName)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
}

private func move(_ uci: String) -> ChessMove { ChessMove(uci: uci)! }

// Nur ein SFEngine je Prozess, deshalb ein einziger Durchlauf.
@Suite struct StockfishAdapterTests {
    @Test(.enabled(if: asset(EngineAssets.stockfishNetwork) != nil), .timeLimit(.minutes(15)))
    func searchAnalyseCancel() async throws {
        let transport = StockfishTransport(networkFileURL: try #require(asset(EngineAssets.stockfishNetwork)))
        let engine = StockfishService(transport: transport)

        // Vorläufig, nur zur Fehlersuche: Wie weit kommt die Suche in der App-Grenze von einer Sekunde?
        let open = EnginePosition(moves: ["e2e4", "e7e5"])
        func show(_ name: String, _ limit: SearchLimit) async throws {
            let start = ContinuousClock.now
            let lines = try await engine.evaluate(open, limit: limit, multiPV: 3).lines
            print("MESSUNG \(name) \(ContinuousClock.now - start):", lines.map { "\($0.pv.first ?? "-") \($0.score) t\($0.depth)" })
        }
        try await show("aufwärmen", SearchLimit(nodes: 100))
        for nodes in [50, 100, 200, 300, 500, 700, 1000, 1500, 2000, 3000, 5000, 8000, 12_000, 20_000] {
            for _ in 1...2 {
                await transport.send("setoption name Clear Hash")
                try await show("kalt \(nodes) Knoten", SearchLimit(nodes: nodes))
            }
        }
        for time in [1, 5, 10, 20, 50, 100, 200, 500, 1000] {
            await transport.send("setoption name Clear Hash")
            try await show("kalt \(time) ms", SearchLimit(moveTimeMilliseconds: time))
        }

        let mate = try await engine.evaluate(EnginePosition(startFEN: "6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1"),
                                             limit: SearchLimit(depth: 8), multiPV: 1)
        #expect(mate.best?.score == .mate(1))
        #expect(mate.best?.pv.first == "a1a8")

        let weak = try await engine.move(for: EnginePosition(), opponent: .stockfish(elo: 1320))
        #expect(ChessGame().isLegal(weak))

        let lines = try await engine.evaluate(EnginePosition(), limit: SearchLimit(depth: 10), multiPV: 3).lines
        #expect(lines.count == 3)

        let long = Task {
            try await engine.evaluate(EnginePosition(), limit: SearchLimit(moveTimeMilliseconds: 60_000), multiPV: 1)
        }
        try await Task.sleep(for: .milliseconds(500))
        long.cancel()
        await #expect(throws: CancellationError.self) { try await long.value }
        let after = try await engine.move(for: EnginePosition(moves: ["e2e4"]), opponent: .stockfish(elo: nil))
        #expect(try ChessGame(moves: [move("e2e4")]).isLegal(after))

        await transport.stop()
    }
}

private struct ReferenceCase: Decodable {
    var id: String
    var fen: String
    var moves: [String]
    var eloSelf: Float
    var eloOpponent: Float
    var probabilities: [String: Double]
}

private func probabilities(
    _ inference: OnnxMaiaInference, _ game: ChessGame, eloSelf: Float, eloOpponent: Float
) async throws -> (moves: [ChessMove: Double], value: [Float]) {
    let output = try await inference.run(
        tokens: MaiaEncoding.tokens(placement: game.placement, sideToMove: game.sideToMove),
        eloSelf: eloSelf, eloOpponent: eloOpponent)
    let result = try MaiaEncoding.probabilities(logits: output.policy, moves: game.legalMoves, side: game.sideToMove)
    return (result, output.value)
}

@Suite(.serialized) struct MaiaAdapterTests {
    @Test(.enabled(if: asset(EngineAssets.maia5M) != nil))
    func startPosition() async throws {
        let inference = try OnnxMaiaInference(modelURL: try #require(asset(EngineAssets.maia5M)))
        let result = try await probabilities(inference, ChessGame(), eloSelf: 1500, eloOpponent: 1500)
        let top = result.moves.max { $0.value < $1.value }?.key
        #expect(top == move("e2e4") || top == move("d2d4"))
        #expect(result.value.count == 3)
        #expect(result.value.allSatisfy { $0.isFinite })
    }

    @Test(.enabled(if: asset(EngineAssets.maia5M) != nil))
    func colourFlippedTwinMatches() async throws {
        let inference = try OnnxMaiaInference(modelURL: try #require(asset(EngineAssets.maia5M)))
        let white = try #require(ChessGame(fen: "4k3/pp3ppp/2n5/8/2B1P3/8/PPP2PPP/4K3 w - - 0 1"))
        let black = try #require(ChessGame(fen: "4k3/ppp2ppp/8/2b1p3/8/2N5/PP3PPP/4K3 b - - 0 1"))
        let first = try await probabilities(inference, white, eloSelf: 1500, eloOpponent: 1500)
        let second = try await probabilities(inference, black, eloSelf: 1500, eloOpponent: 1500)
        #expect(first.moves.count == second.moves.count)
        for (candidate, probability) in first.moves {
            let from = try #require(Square(index: candidate.from.index ^ 56))
            let to = try #require(Square(index: candidate.to.index ^ 56))
            let mirrored = ChessMove(from: from, to: to, promotion: candidate.promotion)
            #expect(abs(probability - (second.moves[mirrored] ?? -1)) < 1e-4, "\(candidate)")
        }
    }

    /// Belegt Eingabereihenfolge und Elo-Skalierung gegen die Referenz aus MaiaEmbedded.
    @Test(.enabled(if: asset(EngineAssets.maia79M) != nil), .timeLimit(.minutes(5)))
    func matchesReference() async throws {
        let inference = try OnnxMaiaInference(modelURL: try #require(asset(EngineAssets.maia79M)))
        let url = try #require(Bundle.module.url(forResource: "maia79m-reference", withExtension: "json", subdirectory: "Fixtures"))
        for reference in try JSONDecoder().decode([ReferenceCase].self, from: Data(contentsOf: url)) {
            let game = try ChessGame(startFEN: reference.fen, moves: reference.moves.map(move))
            let result = try await probabilities(inference, game, eloSelf: reference.eloSelf, eloOpponent: reference.eloOpponent)
            let expectedTop = reference.probabilities.max { $0.value < $1.value }?.key
            #expect(result.moves.max { $0.value < $1.value }?.key.uci == expectedTop, "\(reference.id)")
            for (uci, probability) in reference.probabilities {
                #expect(abs((result.moves[move(uci)] ?? -1) - probability) < 0.02, "\(reference.id) \(uci)")
            }
        }
    }
}

@Suite struct EngineAssetStoreTests {
    private let directory = URL.temporaryDirectory.appending(path: "assets-\(UUID().uuidString)")

    private func sample(sha256: String) throws -> EngineAsset {
        let source = URL.temporaryDirectory.appending(path: "source-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: source)
        return EngineAsset(fileName: "test.bin", url: source, byteSize: 3, sha256: sha256)
    }

    @Test func downloadVerifyDelete() async throws {
        let store = EngineAssetStore(directory: directory)
        let asset = try sample(sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(store.url(for: asset) == nil)
        for try await _ in store.download(asset) {}
        #expect(store.url(for: asset) != nil)
        try store.delete(asset)
        #expect(store.url(for: asset) == nil)
    }

    @Test func wrongChecksumLeavesNothing() async throws {
        let store = EngineAssetStore(directory: directory)
        let asset = try sample(sha256: String(repeating: "0", count: 64))
        await #expect(throws: EngineError.self) {
            for try await _ in store.download(asset) {}
        }
        #expect(store.url(for: asset) == nil)
    }
}
