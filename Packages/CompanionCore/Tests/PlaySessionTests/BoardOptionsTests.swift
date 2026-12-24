import BoardLink
import ChessDomain
import Foundation
import Testing
@testable import PlaySession

/// Spec B5: Ton, Blinken und Selbsttest.
@MainActor @Suite struct BoardOptionsTests {
    private let answered = try! ChessGame(moves: ["e2e4", "e7e5"].map { ChessMove(uci: $0)! })
    private let answer: Set<Square> = [Square("e7")!, Square("e5")!]

    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    /// Brett zeigt 1. e4, der Gegner hat e5 geantwortet.
    private func waitingForAnswer(_ configure: (BoardHub) -> Void) async throws -> (SimulatedBoard, BoardHub) {
        let first = try ChessGame(moves: [ChessMove(uci: "e2e4")!])
        let board = SimulatedBoard(placement: first.placement)
        let hub = BoardHub(connection: board)
        configure(hub)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(first, playerSide: .white) { _ in }
        try await Task.sleep(for: .milliseconds(400))
        hub.update(answered, playerSide: .white)
        return (board, hub)
    }

    @Test func opponentMoveSoundsOnce() async throws {
        let (board, hub) = try await waitingForAnswer { $0.playsTones = true }
        await eventually("Ton") { board.tones == [.opponentMove] }
        hub.update(answered, playerSide: .white)
        try await Task.sleep(for: .milliseconds(100))
        #expect(board.tones == [.opponentMove])
    }

    @Test func wrongPositionSoundsOnce() async throws {
        let board = SimulatedBoard(placement: .empty)
        let hub = BoardHub(connection: board)
        hub.playsTones = true
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        await eventually("Ton") { board.tones == [.attention] }
    }

    @Test func silentAndSteadyByDefault() async throws {
        let (board, hub) = try await waitingForAnswer { _ in }
        await eventually("LEDs an") { board.leds.squares == answer }
        let count = board.ledPatterns.count
        try await Task.sleep(for: .milliseconds(1500))
        #expect(board.ledPatterns.count == count)
        #expect(board.tones.isEmpty)
        hub.detach()
    }

    @Test func opponentMoveBlinksUntilExecuted() async throws {
        let (board, hub) = try await waitingForAnswer { $0.blinksOpponentMove = true }
        let lit = LEDPattern(answer)
        await eventually("blinkt") { board.ledPatterns.suffix(4) == [lit, .off, lit, .off] || board.ledPatterns.suffix(4) == [.off, lit, .off, lit] }
        #expect(hub.litSquares == answer, "Der Bildschirm blinkt nicht mit")
        board.move(from: Square("e7")!, to: Square("e5")!)
        await eventually("ausgeführt") { hub.status == .inSync && board.leds == .off }
        // War gerade die dunkle Phase, ist das abschließende Aus noch unterwegs.
        try await Task.sleep(for: .milliseconds(100))
        let count = board.ledPatterns.count
        try await Task.sleep(for: .milliseconds(1500))
        #expect(board.ledPatterns.count == count)
    }

    @Test func selfTestLightsEverySquareAndSounds() async throws {
        let board = SimulatedBoard()
        let hub = BoardHub(connection: board)
        hub.runSelfTest()
        #expect(!hub.isTesting, "Ohne Brett gibt es nichts zu testen")
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.runSelfTest()
        #expect(hub.isTesting)
        await eventually("fertig") { !hub.isTesting }
        await eventually("LEDs aus") { board.leds == .off }
        #expect(board.ledPatterns.reduce(into: Set()) { $0.formUnion($1.squares) } == Set(Square.allCases))
        #expect(board.tones == [.opponentMove])
        #expect(hub.litSquares.isEmpty)
    }

    @Test func gameEndsSelfTest() async throws {
        let board = SimulatedBoard()
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.runSelfTest()
        try await Task.sleep(for: .milliseconds(300))
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        #expect(!hub.isTesting)
        #expect(hub.litSquares.isEmpty)
        await eventually("LEDs aus") { board.leds == .off }
    }
}
