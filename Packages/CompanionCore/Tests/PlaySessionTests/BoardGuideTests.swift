import BoardLink
import ChessDomain
import Testing
@testable import PlaySession

private func game(_ moves: String...) throws -> ChessGame { try ChessGame(moves: moves.map { ChessMove(uci: $0)! }) }
private func sq(_ names: String...) -> [Square] { names.map { Square($0)! } }

@Suite struct BoardGuideTests {
    @Test func opponentMoves() throws {
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "g8f6")!), game: try game("e2e4", "g8f6")) == "Springer g8 zieht nach f6")
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "e4d5")!), game: try game("e2e4", "d7d5", "e4d5")) == "Bauer e4 schlägt auf d5")
        let castled = try game("e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "e1g1")
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "e1g1")!), game: castled) == "Führe die kurze Rochade aus")
    }

    @Test func promotion() throws {
        var game = ChessGame(fen: "8/P6k/8/8/8/8/7K/8 w - - 0 1")!
        try game.play(ChessMove(uci: "a7a8q")!)
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "a7a8q")!), game: game) == "Zieh den Bauern nach a8 und tausch ihn gegen eine Dame")
    }

    @Test func mismatches() throws {
        let start = ChessGame()
        #expect(BoardGuide.text(for: .mismatch(sq("d1")), game: start) == "Auf d1 gehört die weiße Dame")
        #expect(BoardGuide.text(for: .mismatch(sq("e4", "g8")), game: start) == "Auf g8 gehört der schwarze Springer, dazu 1 weiteres Feld")
        #expect(BoardGuide.text(for: .mismatch(sq("e4")), game: start) == "e4 muss leer sein")
        #expect(BoardGuide.text(for: .mismatch(Array(Square.allCases.prefix(8))), game: start) == "Stell die Grundstellung auf")
        #expect(BoardGuide.text(for: .inSync, game: start) == nil)
    }
}

@Suite struct PieceTrackerTests {
    @Test func movedPieceKeepsIdentity() throws {
        var tracker = PieceTracker(.start)
        let knight = tracker.tokens.first { $0.square == Square("g1")! }!.id
        tracker.update(to: try game("g1f3").placement)
        #expect(tracker.tokens.first { $0.square == Square("f3")! }?.id == knight)
        #expect(tracker.tokens.count == 32)
    }

    @Test func captureRemovesOnlyVictim() throws {
        var tracker = PieceTracker(try game("e2e4", "d7d5").placement)
        let pawn = tracker.tokens.first { $0.square == Square("e4")! }!.id
        tracker.update(to: try game("e2e4", "d7d5", "e4d5").placement)
        #expect(tracker.tokens.count == 31)
        #expect(tracker.tokens.first { $0.square == Square("d5")! }?.id == pawn)
    }

    @Test func promotionKeepsIdentity() {
        var tracker = PieceTracker(Placement(fen: "8/P6k/8/8/8/8/7K/8")!)
        let pawn = tracker.tokens.first { $0.piece.kind == .pawn }!.id
        tracker.update(to: Placement(fen: "Q7/7k/8/8/8/8/7K/8")!)
        #expect(tracker.tokens.first { $0.piece.kind == .queen }?.id == pawn)
    }
}
