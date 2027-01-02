import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct QuickOpponent: MoveProvider {
    var reply = "e7e5"
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { ChessMove(uci: reply)! }
}

/// Spec P26: Zeitfolge am Anfang und am Ende der Partie.
@MainActor @Suite struct KeyMomentsTests {
    private static let foolsMate = "f2f3 e7e5 g2g4"

    private func played(_ moves: String) throws -> ChessGame {
        var game = ChessGame()
        for move in moves.split(separator: " ") { try game.play(ChessMove(uci: String(move))!) }
        return game
    }

    private func session(_ moves: String, side: Side = .black, isTwoPlayer: Bool = false, at place: GameEnding.Place = .screen) throws -> GameSession {
        let record = GameRecord(opponent: isTwoPlayer ? nil : .maia(.small, elo: 1500), playerSide: side, moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! })
        let session = try GameSession(record: record, opponent: QuickOpponent())
        session.endingPlace = { place }
        return session
    }

    private func ending(at place: GameEnding.Place, isWon: Bool = true) throws -> GameEnding {
        GameEnding(at: place, move: try played(Self.foolsMate + " d8h4").lastMove, isMate: true, isWon: isWon)
    }

    // MARK: - Ende

    /// Erst wirkt der Zug, dann legt sich das Brett hin, dann fällt der König, dann kommt alles andere zusammen.
    @Test func theMoveComesFirst() throws {
        let marks = try ending(at: .screen).marks
        #expect(marks.map(\.step) == [.pause, .table, .fall, .impact, .result, .cheer])
        #expect(marks.map(\.time) == marks.map(\.time).sorted())
        // Eine Viertelsekunde gleitet die Figur, dann steht sie eine halbe.
        #expect(marks[1].time == .milliseconds(750))
        #expect(try #require(marks.last).time < .seconds(3), "Länger wartet niemand gern")
    }

    @Test func atTheBoardTheEyesNeedLonger() throws {
        let marks = try ending(at: .board(in3D: true)).marks
        #expect(marks.map(\.step) == [.pause, .fall, .impact, .result, .cheer], "In 3D liegt das Brett schon")
        #expect(marks[1].time == .milliseconds(1150))
        #expect(try ending(at: .board(in3D: false)).marks.map(\.step) == [.pause, .result, .cheer])
    }

    @Test func reducedMotionKeepsThePause() throws {
        #expect(try ending(at: .still).marks.map(\.step) == [.pause, .result, .cheer])
        #expect(try ending(at: .still).marks[1].time == .milliseconds(750))
    }

    @Test func lossAndDrawStayCalm() throws { #expect(try ending(at: .screen, isWon: false).marks.map(\.step) == [.pause, .result, .cheer]) }

    @Test func withoutAMoveThereIsNothingToWaitFor() {
        #expect(GameEnding(at: .screen, move: nil, isMate: false, isWon: false).marks.map(\.step) == [.cheer])
        #expect(GameEnding(at: .screen, move: nil, isMate: false, isWon: true).marks.map(\.step) == [.pause, .table, .result, .cheer], "Kein König fällt, wenn der Gegner aufgibt")
    }

    @Test func aPromotionFinishesFirst() throws {
        var game = ChessGame(fen: "k7/5P2/1K6/8/8/8/8/8 w - - 0 1")!
        try game.play(ChessMove(uci: "f7f8q")!)
        let marks = GameEnding(at: .screen, move: game.lastMove, isMate: true, isWon: true).marks
        #expect(marks[1].time > PieceExchange.landing)
        #expect(GameEnding(at: .still, move: game.lastMove, isMate: true, isWon: true).marks[1].time == .milliseconds(750))
    }

    @Test func theResultWaitsForTheMove() async throws {
        let session = try session(Self.foolsMate)
        session.start()
        #expect(session.ending == nil)
        session.play(ChessMove(uci: "d8h4")!)
        #expect(session.isEnded && session.isWonHere && !session.showsResult && session.ending == .pause)
        #expect(session.statusText == "Schachmatt" && session.statusDetail == "Dame nach h4")
        #expect(!session.exits.isEmpty, "Die Wege hinaus wechseln erst mit dem Ergebnis")
        #expect(!session.canTakeBack)
        #expect(!session.soundMoment(isAtBoard: false, reads: []).isWon)
        await eventually("König fällt") { session.fallenKing == Square("e1") }
        await eventually("Feier") { session.ending == .cheer }
        #expect(session.statusText == "Gewonnen" && session.exits.isEmpty)
        #expect(session.soundMoment(isAtBoard: false, reads: []).isWon)
    }

    @Test func skippingGoesStraightToTheResult() async throws {
        let session = try session(Self.foolsMate)
        session.start()
        session.skipEnding()
        #expect(session.ending == nil)
        session.play(ChessMove(uci: "d8h4")!)
        session.skipEnding()
        #expect(session.showsResult && session.ending == .result && session.fallenKing == Square("e1"))
        await eventually("Feier") { session.ending == .cheer }
    }

    /// Niemand sieht zu, also steht das Ergebnis sofort da.
    @Test func unseenItIsOverAtOnce() throws {
        let session = try session(Self.foolsMate, at: .unseen)
        session.start()
        session.play(ChessMove(uci: "d8h4")!)
        #expect(session.ending == .cheer && session.fallenKing == nil)
    }

    @Test func resigningNeedsNoPause() throws {
        let session = try session("e2e4 e7e5", side: .white)
        session.start()
        session.resign()
        #expect(session.ending == .cheer && session.statusText == "Verloren")
    }

    // MARK: - Anfang

    @Test func firstTheBoardThenTheRest() {
        let entrance = GameEntrance(.appears, staysOnTable: false)
        #expect(entrance.marks.map(\.step) == [.waiting, .board, .turn, .rest, .all])
        #expect(entrance.marks.map(\.time) == entrance.marks.map(\.time).sorted())
        #expect(entrance.length < .seconds(2))
        #expect(GameEntrance(.appears, staysOnTable: true).marks.map(\.step) == [.waiting, .board, .rest, .all], "Am Brett bleibt es in 3D")
        #expect(GameEntrance(.still, staysOnTable: false).marks.map(\.step) == [.waiting, .board, .rest, .all])
        #expect(GameEntrance(.stays, staysOnTable: false).length < entrance.length, "Wer weiterspielt, kennt das Brett schon")
    }

    @Test func theClockWaitsForTheScreen() async throws {
        let session = try session("e2e4 e7e5", side: .white)
        session.start(after: .milliseconds(200))
        #expect(session.phase == .playerToMove && session.clock.running == nil)
        await eventually("Uhr läuft") { session.clock.running == .white }
    }

    @Test func aMoveStartsTheClockEarlier() throws {
        let session = try session("e2e4 e7e5", side: .white, isTwoPlayer: true)
        session.start(after: .seconds(60))
        session.play(ChessMove(uci: "g1f3")!)
        #expect(session.clock.running == .black)
    }

    @Test func theComputerWaitsForTheScreen() throws {
        let session = try session("", side: .black)
        let before = ContinuousClock.now
        session.start(after: .seconds(60))
        #expect(try #require(session.earliestReply) >= before + .seconds(60))
        session.pause()
    }

    // MARK: - Umwandlung

    @Test func thePawnLeavesAndAnotherPieceArrives() throws {
        var game = ChessGame(fen: "3r3k/4P3/8/8/8/8/8/K7 w - - 0 1")!
        var tracker = PieceTracker(game.placement)
        let pawn = try #require(tracker.tokens.first { $0.piece == Piece(.white, .pawn) })
        try game.play(ChessMove(uci: "e7d8q")!)
        let isExchange = tracker.advancePawn(to: game.placement)
        #expect(isExchange)
        let moved = try #require(tracker.tokens.first { $0.square == Square("d8") })
        #expect(moved.id == pawn.id && moved.piece.kind == .pawn && moved.exchange == .leaves)
        #expect(tracker.tokens.count == 3, "Der geschlagene Turm ist weg")
        tracker.exchange(to: game.placement)
        let queen = try #require(tracker.tokens.first { $0.exchange == .arrives })
        #expect(queen.id != pawn.id && queen.piece == Piece(.white, .queen) && queen.square == Square("d8") && queen.isAway, "Sie liegt neben dem Brett bereit")
        #expect(tracker.tokens.first { $0.id == pawn.id }?.isAway == false)
        tracker.move(.leaves)
        #expect(tracker.tokens.filter(\.isAway).count == 2)
        tracker.move(.arrives)
        #expect(tracker.tokens.filter(\.isAway).map(\.id) == [pawn.id])
        tracker.endExchange()
        #expect(tracker.tokens.count == 3 && tracker.tokens.allSatisfy { $0.exchange == nil && !$0.isAway })
    }

    @Test func otherMovesAreNoExchange() throws {
        for moves in ["e2e4", "e2e4 d7d5 e4d5", "e2e4 e7e5 g1f3 g8f6 f1c4 f8c5 e1g1"] {
            let game = try played(moves)
            var before = game
            before.undo()
            var tracker = PieceTracker(before.placement)
            let old = tracker
            let isExchange = tracker.advancePawn(to: game.placement)
            #expect(!isExchange && tracker == old)
        }
    }

    /// Der Gegner antwortet schon, oder der Zug wird zurückgenommen.
    @Test func anotherMoveEndsTheExchange() throws {
        let start = ChessGame(fen: "7k/4P3/8/8/8/8/8/K7 w - - 0 1")!
        var game = start
        try game.play(ChessMove(uci: "e7e8q")!)
        var tracker = PieceTracker(start.placement)
        let isExchange = tracker.advancePawn(to: game.placement)
        #expect(isExchange)
        var back = tracker
        back.update(to: start.placement)
        #expect(back.tokens.first { $0.square == Square("e7") }?.exchange == nil)
        var late = tracker
        late.exchange(to: game.placement)
        late.move(.leaves)
        try game.play(ChessMove(uci: "h8h7")!)
        late.update(to: game.placement)
        #expect(late.tokens.count == 3 && late.tokens.allSatisfy { !$0.isAway && $0.exchange == nil }, "Mitten im Tausch steht die neue Figur gleich da")
        tracker.update(to: game.placement)
        #expect(tracker.tokens.first { $0.square == Square("e8") }.map { $0.piece.kind == .queen && $0.exchange == nil } == true)
    }
}
