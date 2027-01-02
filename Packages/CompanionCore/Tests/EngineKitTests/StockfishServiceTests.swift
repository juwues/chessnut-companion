import ChessDomain
import EngineKit
import Testing

private func service(_ transport: FakeTransport, timeout: Duration = .seconds(5)) -> StockfishService {
    StockfishService(transport: transport, threads: 2, hashMB: 32, thinkTime: { _ in 10 },
                     handshakeTimeout: timeout, searchGrace: timeout)
}

private let start = EnginePosition()

@Suite(.timeLimit(.minutes(1))) struct StockfishServiceTests {
    @Test func handshakeOnceAndOpponentOptions() async throws {
        let transport = FakeTransport([.lines(["bestmove d7d5"])])
        let engine = service(transport)
        let move = try await engine.move(for: EnginePosition(moves: ["d2d4"]), opponent: .stockfish(elo: 1500))
        #expect(move == ChessMove(uci: "d7d5"))
        _ = try await engine.move(for: start, opponent: .stockfish(elo: nil))
        let sent = await transport.sent
        #expect(await transport.startCount == 1)
        #expect(sent.contains("setoption name Threads value 2"))
        #expect(sent.contains("setoption name Hash value 32"))
        #expect(sent.contains("setoption name UCI_Elo value 1500"))
        #expect(sent.contains("position fen \(ChessGame.standardFEN) moves d2d4"))
        #expect(sent.contains("go movetime 10"))
        #expect(sent.last { $0.contains("UCI_LimitStrength") } == "setoption name UCI_LimitStrength value false")
    }

    @Test func eloClampAndFullStrength() async throws {
        let transport = FakeTransport()
        let engine = service(transport)
        _ = try await engine.move(for: start, opponent: .stockfish(elo: 100))
        #expect(await transport.sent.contains("setoption name UCI_Elo value 1320"))
        _ = try await engine.move(for: start, opponent: .stockfish(elo: 3300))
        #expect(await transport.sent.last { $0.contains("UCI_LimitStrength") } == "setoption name UCI_LimitStrength value false")
    }

    @Test func thinkTimeScales() {
        #expect(StockfishService.defaultThinkTime(1320) == 600)
        #expect(StockfishService.defaultThinkTime(3190) == 1500)
        #expect(StockfishService.defaultThinkTime(nil) == 1500)
    }

    @Test func maiaIsNotHandled() async {
        await #expect(throws: EngineError.self) {
            try await service(FakeTransport()).move(for: start, opponent: .maia(.small, elo: 1500))
        }
    }

    @Test func noneMeansNoLegalMove() async {
        await #expect(throws: EngineError.noLegalMove) {
            try await service(FakeTransport([.lines(["bestmove (none)"])])).move(for: start, opponent: .stockfish(elo: nil))
        }
    }

    @Test func analysisResetsLimitsAndReturnsLastCompleteDepth() async throws {
        let transport = FakeTransport([.lines(["bestmove e2e4"]), .lines([
            "info depth 1 multipv 1 score cp 10 pv e2e4",
            "info depth 1 multipv 2 score cp 5 pv d2d4",
            "info depth 2 multipv 2 score cp 20 pv d2d4 d7d5",
            "info depth 2 multipv 1 score cp 30 pv e2e4 e7e5",
            "info depth 3 multipv 1 score cp 99 pv g1f3",
            "info depth 3 multipv 2 score cp 98 lowerbound pv c2c4",
            "bestmove g1f3",
        ])])
        let engine = service(transport)
        _ = try await engine.move(for: start, opponent: .stockfish(elo: 1500))
        let result = try await engine.evaluate(start, limit: SearchLimit(depth: 3), multiPV: 2)
        #expect(result.lines == [
            EngineLine(score: .centipawns(30), pv: ["e2e4", "e7e5"], depth: 2),
            EngineLine(score: .centipawns(20), pv: ["d2d4", "d7d5"], depth: 2),
        ])
        let sent = await transport.sent
        #expect(sent.contains("setoption name MultiPV value 2"))
        #expect(sent.contains("go depth 3"))
        #expect(sent.last { $0.contains("UCI_LimitStrength") } == "setoption name UCI_LimitStrength value false")
    }

    /// Nach dem Abbruch bei Tiefe 3 nennt Stockfish die Züge der Tiefe 2 noch einmal, um einen Platz verschoben.
    @Test func everyLineBeginsWithAnotherMove() async throws {
        let transport = FakeTransport([.lines([
            "info depth 2 multipv 1 score cp 30 pv e2e4 e7e5",
            "info depth 2 multipv 2 score cp 20 pv d2d4 d7d5",
            "info depth 2 multipv 3 score cp 10 pv g1f3 d7d5",
            "info depth 3 multipv 1 score cp 35 pv g1f3 g8f6",
            "info depth 2 multipv 2 score cp 30 pv e2e4 e7e5",
            "info depth 2 multipv 3 score cp 20 pv d2d4 d7d5",
            "bestmove g1f3",
        ])])
        let lines = try await service(transport).evaluate(start, limit: SearchLimit(depth: 3), multiPV: 3).lines
        #expect(lines.map(\.firstMove) == ["e2e4", "d2d4", "g1f3"].map(ChessMove.init(uci:)))
    }

    @Test func terminalPositionsSkipEngine() async throws {
        let transport = FakeTransport()
        let engine = service(transport)
        let mate = try await engine.evaluate(EnginePosition(moves: ["f2f3", "e7e5", "g2g4", "d8h4"]),
                                             limit: SearchLimit(depth: 5), multiPV: 3)
        #expect(mate.lines == [EngineLine(score: .mate(0), pv: [], depth: 0)])
        let stalemate = try await engine.evaluate(EnginePosition(startFEN: "7k/5K2/6Q1/8/8/8/8/8 b - - 0 1"),
                                                  limit: SearchLimit(depth: 5), multiPV: 1)
        #expect(stalemate.best?.score == .centipawns(0))
        #expect(await transport.sent.isEmpty)
    }

    @Test func cancellationSwallowsOldBestmove() async throws {
        let transport = FakeTransport([.afterStop(["info depth 1 score cp 1 pv a2a3", "bestmove a2a3"]),
                                       .lines(["bestmove d2d4"])])
        let engine = service(transport)
        let first = Task { try await engine.move(for: start, opponent: .stockfish(elo: nil)) }
        await transport.waitForGo(1)
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        let second = try await engine.move(for: start, opponent: .stockfish(elo: nil))
        #expect(second == ChessMove(uci: "d2d4"))
        #expect(await transport.sent.count { $0 == "stop" } == 1)
    }

    @Test func cancelledWaiterNeverStartsAndOrderIsFIFO() async throws {
        let transport = FakeTransport([.afterStop(["bestmove a2a3"]), .lines(["bestmove d7d5"])])
        let engine = service(transport)
        let first = Task { try await engine.move(for: start, opponent: .stockfish(elo: nil)) }
        await transport.waitForGo(1)
        let second = Task { try await engine.move(for: EnginePosition(moves: ["h2h3"]), opponent: .stockfish(elo: nil)) }
        try await Task.sleep(for: .milliseconds(20))
        let third = Task { try await engine.move(for: EnginePosition(moves: ["b2b3"]), opponent: .stockfish(elo: nil)) }
        try await Task.sleep(for: .milliseconds(20))
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(await transport.goCount == 1)
        first.cancel()
        #expect(try await third.value == ChessMove(uci: "d7d5"))
        let sent = await transport.sent
        #expect(!sent.contains { $0.hasSuffix("moves h2h3") })
    }

    @Test func immediateCancellationLeavesServiceUsable() async throws {
        let transport = FakeTransport()
        let engine = service(transport)
        for _ in 0..<30 {
            let task = Task { try await engine.move(for: start, opponent: .stockfish(elo: nil)) }
            task.cancel()
            _ = try? await task.value
        }
        #expect(try await engine.move(for: start, opponent: .stockfish(elo: nil)) == ChessMove(uci: "e2e4"))
    }

    @Test func engineErrorFailsAndRestarts() async throws {
        let transport = FakeTransport([.lines(["info string StockfishEmbedded error: kaputt"])])
        let engine = service(transport)
        await #expect(throws: EngineError.failed("kaputt")) {
            try await engine.move(for: start, opponent: .stockfish(elo: nil))
        }
        _ = try await engine.move(for: start, opponent: .stockfish(elo: nil))
        #expect(await transport.startCount == 2)
        #expect(await transport.stopCount == 1)
    }

    @Test func handshakeTimeout() async {
        let transport = FakeTransport(answersHandshake: false)
        await #expect(throws: EngineError.self) {
            try await service(transport, timeout: .milliseconds(50)).move(for: start, opponent: .stockfish(elo: nil))
        }
        #expect(await transport.stopCount == 1)
    }

    @Test func searchTimeoutRecovers() async throws {
        let transport = FakeTransport([.silent])
        let engine = service(transport, timeout: .milliseconds(50))
        await #expect(throws: EngineError.self) { try await engine.move(for: start, opponent: .stockfish(elo: nil)) }
        _ = try await engine.move(for: start, opponent: .stockfish(elo: nil))
        #expect(await transport.startCount == 2)
    }

    @Test func cancelledSearchWithoutBestmoveStillEnds() async throws {
        let transport = FakeTransport([.silent])
        let engine = StockfishService(transport: transport, thinkTime: { _ in 60_000 }, searchGrace: .milliseconds(50))
        let task = Task { try await engine.move(for: start, opponent: .stockfish(elo: nil)) }
        await transport.waitForGo(1)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await transport.stopCount == 1)
    }
}
