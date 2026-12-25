import BoardLink
import ChessDomain
import Testing
@testable import PlaySession

private func game(_ moves: String...) throws -> ChessGame { try ChessGame(moves: moves.map { ChessMove(uci: $0)! }) }
private func sq(_ names: String...) -> [Square] { names.map { Square($0)! } }

@Suite struct BoardGuideTests {
    @Test func opponentMoves() throws {
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "g8f6")!), game: try game("e2e4", "g8f6")) == "Springer g8 zieht nach f6")
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "e4d5")!), game: try game("e2e4", "d7d5", "e4d5")) == "Bauer e4 schlägt den Bauern auf d5")
        let castled = try game("e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "e1g1")
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "e1g1")!), game: castled) == "Führe die kurze Rochade aus")
    }

    @Test func promotion() throws {
        var game = ChessGame(fen: "8/P6k/8/8/8/8/7K/8 w - - 0 1")!
        try game.play(ChessMove(uci: "a7a8q")!)
        #expect(BoardGuide.text(for: .executeOpponentMove(ChessMove(uci: "a7a8q")!), game: game) == "Zieh den Bauern nach a8 und tausch ihn gegen eine Dame")
    }

    @Test(arguments: [
        ("r3k2r/8/8/8/1b6/8/8/R3K2R w KQkq - 0 1", "e1 f1 g1 h1", "Im Schach darfst du nicht rochieren. Stell den König zurück auf e1 und den Turm auf h1."),
        ("r3k2r/8/8/8/8/8/8/R3K2R w Qkq - 0 1", "e1 f1 g1 h1", "Rochade geht nicht mehr, König oder Turm haben schon gezogen. Stell den König zurück auf e1 und den Turm auf h1."),
        ("r3k2r/8/8/8/8/8/5q2/R3K2R b KQkq - 0 1", "e8 d8 c8 a8", nil),
        ("3rk3/8/8/8/8/8/8/R3K2R w KQ - 0 1", "e1 d1 c1 a1", "Rochade geht nicht, der König würde über das bedrohte Feld d1 ziehen. Stell den König zurück auf e1 und den Turm auf a1."),
        ("r3k2r/8/8/8/8/8/8/2R1K3 b kq - 0 1", "e8 d8 c8 a8", "Rochade geht nicht, c8 ist bedroht. Stell den König zurück auf e8 und den Turm auf a8."),
        ("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", "e1 h1", nil),
    ] as [(String, String, String?)])
    func forbiddenCastling(fen: String, squares: String, expected: String?) throws {
        let game = try #require(ChessGame(fen: fen))
        let text = BoardGuide.text(for: .mismatch(squares.split(separator: " ").compactMap { Square(String($0)) }), game: game)
        if let expected { #expect(text == expected) } else { #expect(text?.contains("ochade") == false) }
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

    /// Ein Zug gleitet, auch Rochade und Zurücknehmen. Alles andere wird überblendet.
    @Test func distantPositionReplacesMovedPieces() throws {
        let moves = ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6", "e1g1", "f6e4"]
        func placement(_ count: Int) throws -> Placement { try ChessGame(moves: moves.prefix(count).map { ChessMove(uci: $0)! }).placement }
        #expect(!PieceTracker(try placement(6)).isJump(to: try placement(7)))
        #expect(!PieceTracker(try placement(7)).isJump(to: try placement(6)))
        #expect(!PieceTracker(try placement(8)).isJump(to: try placement(7)))
        #expect(PieceTracker(try placement(4)).isJump(to: try placement(2)))
        #expect(PieceTracker(try placement(3)).isJump(to: try placement(6)))

        var tracker = PieceTracker(.start)
        #expect(tracker.isJump(to: try placement(8)))
        let before = Dictionary(uniqueKeysWithValues: tracker.tokens.map { ($0.square, $0.id) })
        tracker.update(to: try placement(8))
        #expect(tracker.tokens.first { $0.square == Square("f3")! }?.id != before[Square("g1")!])
        #expect(tracker.tokens.first { $0.square == Square("a1")! }?.id == before[Square("a1")!])
    }

    @Test func promotionKeepsIdentity() {
        var tracker = PieceTracker(Placement(fen: "8/P6k/8/8/8/8/7K/8")!)
        let pawn = tracker.tokens.first { $0.piece.kind == .pawn }!.id
        tracker.update(to: Placement(fen: "Q7/7k/8/8/8/8/7K/8")!)
        #expect(tracker.tokens.first { $0.piece.kind == .queen }?.id == pawn)
    }
}
