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
        await eventually("Stellung erkannt") { hub.synchronizer.hasMatched }
        hub.update(answered, playerSide: .white)
        return (board, hub)
    }

    @Test func opponentMoveSoundsOnce() async throws {
        let (board, hub) = try await waitingForAnswer { $0.options.playsTones = true }
        await eventually("Ton") { board.tones == [.opponentMove] }
        hub.update(answered, playerSide: .white)
        try await Task.sleep(for: .milliseconds(100))
        #expect(board.tones == [.opponentMove])
    }

    @Test func wrongPositionSoundsOnce() async throws {
        let board = SimulatedBoard(placement: .empty)
        let hub = BoardHub(connection: board)
        hub.options.playsTones = true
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
        let (board, hub) = try await waitingForAnswer { $0.options.blinksOpponentMove = true }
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

    /// Vor einer neuen Partie steht noch die letzte auf dem Brett: Das Zielfeld blinkt immer, der Ton gilt nur der überzähligen Figur.
    @Test func pieceInHandBlinksAndSurplusSounds() async throws {
        let leftover = Placement(fen: "rnbqkbnr/pppppppp/3Q4/8/3NP3/5N2/PPPP1PPP/R1BQKB1R")!
        let board = SimulatedBoard(placement: leftover), hub = BoardHub(connection: board)
        hub.options.playsTones = true
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        #expect(!hub.isSettingUp, "Für die Grundstellung hält die Partie nicht an")
        await eventually("Ton zur Abweichung") { board.tones == [.attention] }
        let shown = board.ledPatterns.count
        board.lift(Square("d6")!)
        await eventually("Ton zur zweiten Dame") { board.tones == [.attention, .attention] }
        // Dunkel bleibt es nur kurz, auf einem langsamen Rechner ist das schon wieder vorbei. Darum zählt, was das Brett bekommen hat.
        await eventually("dunkel") { board.ledPatterns.dropFirst(shown).contains(.off) }
        board.lift(Square("f3")!)
        let lit = LEDPattern([Square("g1")!])
        await eventually("blinkt") { board.ledPatterns.suffix(4) == [lit, .off, lit, .off] || board.ledPatterns.suffix(4) == [.off, lit, .off, lit] }
        #expect(hub.litSquares == lit.squares, "Der Bildschirm blinkt nicht mit")
        board.set(.start)
        await eventually("steht") { hub.status == .inSync && board.leds == .off }
        #expect(board.tones.count == 2)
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

    // MARK: - Tipp (B3)

    /// Grundstellung, Weiß ist am Zug.
    private func usersTurn(showsTargets: Bool = false, placement: Placement = .start) async throws -> (SimulatedBoard, BoardHub) {
        let board = SimulatedBoard(placement: placement)
        let hub = BoardHub(connection: board)
        hub.options.showsLegalTargets = showsTargets
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        await eventually("Stellung erkannt") { hub.synchronizer.hasMatched }
        return (board, hub)
    }

    private let advice = ChessMove(uci: "e2e4")!
    private let advised: Set<Square> = [Square("e2")!, Square("e4")!]

    @Test func hintLightsUpUntilItIsGone() async throws {
        let (board, hub) = try await usersTurn()
        hub.advise(advice)
        await eventually("Tipp leuchtet") { board.leds.squares == advised }
        #expect(hub.litSquares == advised && hub.isShowingAdvice)
        hub.advise(nil)
        await eventually("LEDs aus") { board.leds == .off }
        #expect(hub.litSquares.isEmpty && !hub.isShowingAdvice)
    }

    @Test func hintFollowsARotatedBoard() async throws {
        let (board, hub) = try await usersTurn(placement: Placement.start.rotated)
        hub.advise(advice)
        await eventually("Tipp leuchtet") { board.leds.squares == Set(advised.map(\.rotated)) }
        #expect(hub.litSquares == advised)
    }

    /// Kommt der Tipp, bevor feststeht, wie herum das Brett steht, ziehen die LEDs nach.
    @Test func hintBeforeTheRotationIsKnown() async throws {
        let board = SimulatedBoard(placement: Placement.start.rotated)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        hub.advise(advice)
        await eventually("Tipp leuchtet") { board.leds.squares == Set(advised.map(\.rotated)) }
        #expect(hub.litSquares == advised)
    }

    /// Mit der gezeigten Figur in der Hand sucht man ihr Zielfeld, nicht alle möglichen.
    @Test func hintBeatsLegalTargetsOfItsOwnPiece() async throws {
        let (board, hub) = try await usersTurn(showsTargets: true)
        hub.advise(advice)
        board.lift(Square("e2")!)
        await eventually("angehoben") { if case .lifted = hub.status { true } else { false } }
        #expect(hub.litSquares == advised)
        board.place(Piece(.white, .pawn), on: Square("e2")!)
        await eventually("steht wieder") { hub.status == .inSync }
        board.lift(Square("g1")!)
        await eventually("andere Figur") { hub.litSquares == [Square("f3")!, Square("h3")!] }
    }

    @Test func wrongSquaresComeFirst() async throws {
        let (board, hub) = try await usersTurn()
        hub.advise(advice)
        board.set(.empty)
        await eventually("Abweichung") { if case .mismatch = hub.status { true } else { false } }
        #expect(!hub.isShowingAdvice && !hub.litSquares.isEmpty && hub.litSquares != advised)
        board.set(.start)
        await eventually("Tipp wieder da") { board.leds.squares == advised }
    }

    @Test func detachingForgetsTheHint() async throws {
        let (board, hub) = try await usersTurn()
        hub.advise(advice)
        await eventually("Tipp leuchtet") { board.leds.squares == advised }
        hub.detach()
        await eventually("LEDs aus") { board.leds == .off }
        #expect(!hub.isShowingAdvice)
    }
}
