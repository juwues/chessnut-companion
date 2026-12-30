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

    @Test func mismatches() throws {
        let start = ChessGame()
        #expect(BoardGuide.text(for: .mismatch(sq("d1")), game: start) == "Auf d1 gehört die weiße Dame")
        #expect(BoardGuide.text(for: .mismatch(sq("e4", "g8")), game: start) == "Auf g8 gehört der schwarze Springer, dazu 1 weiteres Feld")
        #expect(BoardGuide.text(for: .mismatch(sq("e4")), game: start) == "e4 muss leer sein")
        #expect(BoardGuide.text(for: .mismatch(Array(Square.allCases.prefix(8))), game: start) == "Stell die Grundstellung auf")
        #expect(BoardGuide.text(for: .inSync, game: start) == nil)
    }
}

/// Spec P13: Überschrift, die man auf Armlänge liest, und ein Satz dazu.
@Suite struct BoardTaskTests {
    private func task(_ moves: [String]) throws -> BoardTask? {
        let moves = moves.map { ChessMove(uci: $0)! }
        return BoardGuide.task(for: .executeOpponentMove(moves.last!), game: try ChessGame(moves: moves))
    }

    private func task(_ uci: String, fen: String) throws -> BoardTask? {
        var game = try #require(ChessGame(fen: fen))
        let move = try #require(ChessMove(uci: uci))
        try game.play(move)
        return BoardGuide.task(for: .executeOpponentMove(move), game: game)
    }

    @Test func opponentMoves() throws {
        #expect(try task(["e2e4", "e7e5"]) == BoardTask("Bauer e7 nach e5", "Zieh ihn nach, die Felder leuchten."))
        #expect(try task(["e2e4", "e7e5", "d1h5"]) == BoardTask("Dame d1 nach h5", "Zieh sie nach, die Felder leuchten."))
        #expect(try task(["e2e4", "d7d5", "e4d5"]) == BoardTask("Bauer e4 schlägt d5", "Nimm den Bauern auf d5 vom Brett. Die Felder leuchten."))
        #expect(try task(["e2e4", "f7f6", "d1h5"]) == BoardTask("Dame d1 nach h5", "Das ist Schach. Zieh sie nach, die Felder leuchten."))
        #expect(try task(["f2f3", "e7e5", "g2g4", "d8h4"]) == BoardTask("Dame d8 nach h4", "Das ist Schachmatt. Zieh sie nach, die Felder leuchten."))
    }

    @Test func specialMoves() throws {
        #expect(try task("e8g8", fen: "4k2r/8/8/8/8/8/8/4K3 b k - 0 1") == BoardTask("Kurze Rochade", "König nach g8, Turm nach f8. Die Felder leuchten."))
        #expect(try task("e1c1", fen: "4k3/8/8/8/8/8/8/R3K3 w Q - 0 1") == BoardTask("Lange Rochade", "König nach c1, Turm nach d1. Die Felder leuchten."))
        #expect(try task("e5d6", fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1") == BoardTask("Bauer e5 schlägt d6", "Nimm den Bauern auf d5 vom Brett. Die Felder leuchten."))
        #expect(try task("a7a8q", fen: "8/P6k/8/8/8/8/7K/8 w - - 0 1") == BoardTask("Bauer a7 nach a8", "Tausch ihn dort gegen eine Dame. Die Felder leuchten."))
        #expect(try task("a7b8n", fen: "1r6/P6k/8/8/8/8/7K/8 w - - 0 1") == BoardTask("Bauer a7 schlägt b8", "Nimm den Turm auf b8 vom Brett und tausch den Bauern gegen einen Springer."))
    }

    /// Die Figur in der Hand geht vor, auch wenn noch viele Felder falsch sind.
    @Test func pieceInHand() throws {
        let start = ChessGame(), d4 = Square("d4")!
        let knight = BoardSyncStatus.placing(Piece(.white, .knight), from: d4, on: Square("g1")!)
        let task = BoardTask("Auf g1 gehört der weiße Springer", "Das Feld blinkt.")
        #expect(BoardGuide.task(for: knight, game: start) == task)
        #expect(BoardGuide.setupTask(for: knight, on: .empty, game: start) == task)
        #expect(BoardGuide.setupText(for: knight, on: .empty, game: start) == task.title)
        let queen = BoardSyncStatus.placing(Piece(.black, .queen), from: d4, on: nil)
        #expect(BoardGuide.setupTask(for: queen, on: .empty, game: start) == BoardTask("Die schwarze Dame kommt weg", "Leg sie neben das Brett."))
        #expect(BoardGuide.text(for: queen, game: start) == "Die schwarze Dame kommt weg")
    }

    @Test func corrections() throws {
        let start = ChessGame()
        #expect(BoardGuide.task(for: .mismatch(sq("d1")), game: start) == BoardTask("Auf d1 gehört die weiße Dame", "Das Feld leuchtet."))
        #expect(BoardGuide.task(for: .mismatch(sq("e4", "g8")), game: start) == BoardTask("Auf g8 gehört der schwarze Springer", "Ein weiteres Feld leuchtet auch."))
        #expect(BoardGuide.task(for: .mismatch(sq("e4", "g8", "h8")), game: start)?.detail == "2 weitere Felder leuchten auch.")
        #expect(BoardGuide.task(for: .mismatch(sq("e4")), game: start) == BoardTask("e4 muss leer sein", "Das Feld leuchtet."))
        #expect(BoardGuide.task(for: .mismatch(sq("e4", "e5")), game: start) == BoardTask("e4, e5 müssen leer sein", "Die Felder leuchten."))
        #expect(BoardGuide.task(for: .mismatch(Array(Square.allCases.prefix(8))), game: start) == BoardTask("Stell die Grundstellung auf", "Leuchtende Felder stimmen noch nicht."))
        #expect(BoardGuide.task(for: .inSync, game: start) == nil)
    }

    /// König zuerst: Was fehlt, ist der Turm auf seinem neuen Feld, nicht auf dem alten.
    @Test func castlingStillNeedsTheRook() throws {
        let game = try #require(ChessGame(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
        #expect(BoardGuide.task(for: .mismatch(sq("f1", "h1")), game: game) == BoardTask("Turm h1 nach f1", "Dann ist die Rochade fertig. Die Felder leuchten."))
        #expect(BoardGuide.text(for: .mismatch(sq("a1", "d1")), game: game) == "Zur Rochade fehlt noch der Turm: a1 nach d1")
        #expect(BoardGuide.task(for: .mismatch(sq("h1")), game: game) == BoardTask("Auf h1 gehört der weiße Turm", "Das Feld leuchtet."))
    }

    @Test func setup() throws {
        let game = try game("e2e4", "e7e5")
        #expect(BoardGuide.setupTask(for: .inSync, on: .start, game: game) == BoardTask("Noch 4 Felder stimmen nicht", "Sie leuchten auf deinem Brett."))
        #expect(BoardGuide.setupTask(for: .inSync, on: nil, game: game) == BoardTask("Stell die gezeigte Stellung auf", "Leuchtende Felder stimmen noch nicht."))
        #expect(BoardGuide.setupTask(for: .mismatch(sq("e4")), on: nil, game: game).title == "Auf e4 gehört der weiße Bauer")
    }
}

/// Spec P13: Erst der Grund, dann, was zu tun ist.
@Suite struct MoveRefusalTests {
    @Test(arguments: [
        ("6k1/8/8/8/8/2r5/1q4K1/8 w - - 0 1", "g2g3", "", "Auf g3 wäre dein König im Schach", "Der Turm auf c3 bedroht das Feld. Stell den König zurück auf g2."),
        ("4k3/8/8/2p5/3p4/4K3/8/8 w - - 0 1", "e3d4", "", "Auf d4 wäre dein König im Schach",
         "Der Bauer auf c5 bedroht das Feld. Stell den König zurück auf e3 und den schwarzen Bauern auf d4."),
        ("4k3/8/8/8/1q6/8/8/R3K1N1 w - - 0 1", "g1f3", "", "Dein König bleibt so im Schach", "Die Dame auf b4 greift ihn an. Stell den Springer zurück auf g1."),
        ("4k3/8/8/8/7q/8/5P2/4K3 w - - 0 1", "f2f3", "", "So stünde dein König im Schach", "Der Bauer schützt ihn vor der Dame auf h4. Stell den Bauern zurück auf f2."),
        ("4k3/8/8/8/8/8/8/Q3K3 w - - 0 1", "a1b3", "", "So zieht die Dame nicht", "Sie zieht gerade oder schräg. Stell die Dame zurück auf a1."),
        ("4k3/8/8/8/q7/8/8/R3K3 w - - 0 1", "a1a6", "", "Der Weg ist versperrt", "Auf a4 steht eine Dame. Stell den Turm zurück auf a1."),
        ("4k3/8/8/8/8/8/P7/4K3 b - - 0 1", "a2a4", "", "Schwarz ist am Zug", "Stell den Bauern zurück auf a2."),
        ("r3k2r/8/8/8/1b6/8/8/R3K2R w KQkq - 0 1", "e1g1", "", "Rochade geht nicht", "Im Schach darfst du nicht rochieren. Stell den König zurück auf e1."),
        ("r3k2r/8/8/8/8/8/8/R3K2R w Qkq - 0 1", "e1g1", "e1 f1 g1 h1", "Rochade geht nicht",
         "König oder Turm haben schon gezogen. Stell den König zurück auf e1 und den Turm auf h1."),
        ("3rk3/8/8/8/8/8/8/R3K2R w KQ - 0 1", "e1c1", "a1 c1 d1 e1", "Rochade geht nicht",
         "Der König würde über das bedrohte Feld d1 ziehen. Stell den König zurück auf e1 und den Turm auf a1."),
        ("r3k2r/8/8/8/8/8/8/2R1K3 b kq - 0 1", "e8c8", "a8 c8 d8 e8", "Rochade geht nicht", "Das Feld c8 ist bedroht. Stell den König zurück auf e8 und den Turm auf a8."),
        ("rn2k3/8/8/8/8/8/8/4K3 b q - 0 1", "e8c8", "a8 c8 d8 e8", "Rochade geht nicht",
         "Zwischen König und Turm steht noch eine Figur. Stell den König zurück auf e8 und den Turm auf a8."),
    ] as [(String, String, String, String, String)])
    func reasonsOnTheBoard(fen: String, uci: String, squares: String, title: String, detail: String) throws {
        let game = try #require(ChessGame(fen: fen)), move = try #require(ChessMove(uci: uci))
        let wrong = squares.isEmpty ? [move.from, move.to] : squares.split(separator: " ").compactMap { Square(String($0)) }
        #expect(BoardGuide.task(for: .forbiddenMove(move, squares: wrong), game: game) == BoardTask(title, detail))
        #expect(BoardGuide.text(for: .forbiddenMove(move, squares: wrong), game: game) == "\(title). \(detail)")
    }

    /// Auf dem Bildschirm zeigen Punkte, wie eine Figur zieht. Erklärt wird nur, was sie nicht verraten.
    @Test func reasonsOnTheScreen() throws {
        let pinned = try #require(ChessGame(fen: "4r1k1/8/8/8/8/8/P3N3/4K3 w - - 0 1"))
        func text(_ from: String, _ to: String?) -> String? { MoveRefusal(from: Square(from)!, to: to.flatMap { Square($0) }, in: pinned)?.explanation }
        let reason = "So stünde dein König im Schach. Der Springer schützt ihn vor dem Turm auf e8."
        #expect(text("e2", nil) == reason)
        #expect(text("e2", "c3") == reason)
        #expect(text("a2", "b3") == nil)
        #expect(text("a2", nil) == nil)
        #expect(text("e1", nil) == nil)
        // Zieht jemand die gefesselte Figur irgendwohin, bleibt der Grund derselbe.
        #expect(text("e2", "e5") == reason)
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

    /// Für die Revanche gehen dieselben Figuren zurück auf ihre Plätze, nur die geschlagenen kommen neu dazu.
    @Test func piecesReturnHomeForTheNextGame() throws {
        var tracker = PieceTracker(try game("e2e4", "d7d5", "e4d5", "d8d5", "b1c3", "g8f6").placement)
        let before = Dictionary(uniqueKeysWithValues: tracker.tokens.map { ($0.id, $0.piece) })
        tracker.update(to: .start, keepsPieces: true)
        #expect(tracker.tokens.count == 32)
        #expect(tracker.tokens.filter { before[$0.id] == $0.piece }.count == 30)
        #expect(tracker.tokens.filter { before[$0.id] == nil }.map(\.piece.kind) == [.pawn, .pawn])
        #expect(tracker.tokens.allSatisfy { Placement.start[$0.square] == $0.piece })
    }

    @Test func promotionKeepsIdentity() {
        var tracker = PieceTracker(Placement(fen: "8/P6k/8/8/8/8/7K/8")!)
        let pawn = tracker.tokens.first { $0.piece.kind == .pawn }!.id
        tracker.update(to: Placement(fen: "Q7/7k/8/8/8/8/7K/8")!)
        #expect(tracker.tokens.first { $0.piece.kind == .queen }?.id == pawn)
    }
}
