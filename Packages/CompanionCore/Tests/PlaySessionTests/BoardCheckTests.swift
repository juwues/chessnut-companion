import BoardLink
import ChessDomain
import Testing
@testable import PlaySession

/// Spec B8: Prüfung eines Bretts, das noch Beta ist.
@MainActor @Suite struct BoardCheckTests {
    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    private func check(_ model: BoardModel, placement: Placement = .start) async -> (SimulatedBoard, BoardHub, BoardCheck) {
        let board = SimulatedBoard(name: model.title, placement: placement), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let check = BoardCheck(hub: hub)
        check.start()
        return (board, hub, check)
    }

    @Test func goesThroughPiecesLightsAndTone() async {
        let (board, hub, check) = await check(.air, placement: .empty)
        #expect(check.parts == [.pieces, .leds, .tone])
        #expect(check.current == .pieces)
        board.set(.start)
        await eventually("Grundstellung erkannt") { check.current == .leds }
        await eventually("leuchtet") { board.leds.squares == BoardCheck.litSquares }
        check.answer(true)
        #expect(check.current == .tone)
        await eventually("dunkel und Ton") { board.leds == .off && board.tones == [.opponentMove] }
        check.repeatTone()
        await eventually("noch einmal") { board.tones.count == 2 }
        check.answer(true)
        #expect(check.current == nil && check.failed.isEmpty)
        #expect(!hub.isTesting)
        #expect(check.report(system: "App 1") == "Brett: Chessnut Air\nFiguren: erkannt\nLEDs: richtig\nTon: zu hören\nApp 1")
    }

    @Test func turnedBoardLightsTheSameSquaresAsOnScreen() async {
        let (board, hub, check) = await check(.pro, placement: Placement.start.rotated)
        await eventually("Grundstellung erkannt") { check.current == .leds }
        await eventually("gedreht") { board.leds.squares == Set(BoardCheck.litSquares.map(\.rotated)) }
        #expect(hub.litSquares == BoardCheck.litSquares)
        check.stop()
        await eventually("dunkel") { board.leds == .off }
    }

    @Test func moveHasNoToneAndTheReportSaysWhatIsWrong() async throws {
        let wrong = try #require(Placement(fen: "8/8/8/8/8/8/8/K7"))
        let (_, _, check) = await check(.move, placement: wrong)
        #expect(check.parts == [.pieces, .leds])
        check.answer(false)
        check.answer(false)
        #expect(check.current == nil && check.failed == [.pieces, .leds])
        #expect(check.report(system: "App 1").contains("Das Brett meldet: 8/8/8/8/8/8/8/K7"))
        #expect(!check.report(system: "App 1").contains("Ton"))
    }

    @Test func lightsComeBackAfterALostConnection() async {
        let (board, hub, check) = await check(.air)
        await eventually("leuchtet") { check.current == .leds && hub.isTesting }
        board.loseConnection()
        await eventually("weg") { !hub.isTesting }
        let count = board.ledPatterns.count
        await board.connect()
        await eventually("leuchtet wieder") { board.ledPatterns.count > count && board.leds.squares == BoardCheck.litSquares }
    }

    @Test func offeredOnlyForBetaBoardsOutsideAGame() async {
        let (_, air, check) = await check(.air)
        #expect(air.offersCheck)
        check.stop()
        air.attach(ChessGame(), playerSide: .white) { _ in }
        #expect(!air.offersCheck)
        let (_, go, _) = await self.check(.go)
        #expect(!go.offersCheck)
    }
}
