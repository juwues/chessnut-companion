import Testing
@testable import ChessDomain

private func play(_ moves: String, from fen: String = ChessGame.standardFEN) throws -> ChessGame {
    try ChessGame(startFEN: fen, moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! })
}

private func perft(_ game: ChessGame, _ depth: Int) -> Int {
    if depth == 0 { return 1 }
    return game.legalMoves.reduce(0) { sum, move in
        var next = game
        try! next.play(move)
        return sum + perft(next, depth - 1)
    }
}

@Suite struct ChessGameTests {
    @Test(arguments: [
        (ChessGame.standardFEN, 3, 8902),
        ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 2, 2039),
        ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 3, 2812),
        ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 2, 264),
        ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 2, 1486),
    ])
    func perftMatchesReference(fen: String, depth: Int, nodes: Int) {
        #expect(perft(ChessGame(fen: fen)!, depth) == nodes)
    }

    @Test func recordsSanAndNumbers() throws {
        let game = try play("e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5c6 d7c6 e1g1")
        #expect(game.moves.map(\.san) == ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Bxc6", "dxc6", "O-O"])
        #expect(game.moves[6].isCapture)
        #expect(game.moves[8].number == 5)
        #expect(game.placement[Square("f1")!] == Piece(.white, .rook))
    }

    @Test func rejectsIllegalMoves() {
        var game = ChessGame()
        #expect(throws: ChessGameError.illegalMove("e2e5")) { try game.play(ChessMove(uci: "e2e5")!) }
        #expect(game.moves.isEmpty)
    }

    @Test func detectsMateAndStopsPlay() throws {
        var game = try play("f2f3 e7e5 g2g4 d8h4")
        #expect(game.outcome == .win(.black, .checkmate))
        #expect(game.checkedKing == Square("e1"))
        #expect(game.lastMove?.san == "Qh4#")
        #expect(game.legalMoves.isEmpty)
        #expect(throws: ChessGameError.gameOver) { try game.play(ChessMove(uci: "a2a3")!) }
        game.undo()
        #expect(game.outcome == nil)
        #expect(game.sideToMove == .black)
    }

    @Test func detectsThreefoldRepetition() throws {
        let game = try play("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8")
        #expect(game.outcome == .draw(.repetition))
    }

    @Test func detectsStalemate() throws {
        let game = try play("c7c8q", from: "k7/2P5/1K6/8/8/8/8/8 w - - 0 1")
        #expect(game.outcome == .win(.white, .checkmate))
        let stale = try play("f1f7", from: "7k/8/8/6K1/8/8/8/5Q2 w - - 0 1")
        #expect(stale.outcome == .draw(.stalemate))
    }

    @Test func evaluatesLoadedPositionForSideToMove() {
        #expect(ChessGame(fen: "k7/2P5/1K6/8/8/8/8/8 w - - 0 1")?.outcome == nil)
        #expect(ChessGame(fen: "k7/2P5/1K6/8/8/8/8/8 b - - 0 1")?.outcome == .draw(.stalemate))
        #expect(ChessGame(fen: "4k3/8/8/8/8/8/4r3/4K3 w - - 0 1")?.checkedKing == Square("e1"))
        #expect(ChessGame(fen: "rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3")?.outcome == .win(.black, .checkmate))
    }

    @Test func promotesToChosenPiece() throws {
        let game = try play("a7a8n", from: "8/P6k/8/8/8/8/8/K7 w - - 0 1")
        #expect(game.placement[Square("a8")!] == Piece(.white, .knight))
        #expect(game.lastMove?.san == "a8=N")
    }

    @Test func enPassantRemovesPawn() throws {
        let game = try play("e2e4 a7a6 e4e5 d7d5 e5d6")
        #expect(game.placement[Square("d5")!] == nil)
        #expect(game.lastMove?.san == "exd6")
    }

    @Test func resignationAndRestore() {
        var game = ChessGame()
        game.resign(.white)
        #expect(game.outcome == .win(.black, .resignation))
        var copy = ChessGame()
        copy.restore(outcome: game.outcome)
        #expect(copy.isOver)
    }

    @Test func convertsEngineLineToSan() {
        #expect(ChessGame().san(forLine: ["e2e4", "e7e5", "g1f3", "a1a8"]) == ["e4", "e5", "Nf3"])
        #expect(ChessGame().move(san: "Nf3") == ChessMove(uci: "g1f3"))
        #expect(ChessGame().move(san: "Nf4") == nil && ChessGame().move(san: "O-O") == nil)
    }

    @Test func fiftyMoveClockResetsOnCapture() throws {
        let game = try play("d4e5", from: "4k3/8/8/4p3/3B4/8/8/4K3 w - - 40 60")
        #expect(game.fen.split(separator: " ")[4] == "0")
    }

    @Test func fenKeepsOnlyRealEnPassantTargets() throws {
        let fields = try play("e2e4").fen.split(separator: " ")
        #expect(fields[1] == "b")
        #expect(fields[2] == "KQkq")
    }
}

@Suite struct PlacementTests {
    @Test func roundTrips() {
        let fen = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R"
        #expect(Placement(fen: fen)?.fen == fen)
        #expect(Placement(fen: "8/8/8") == nil)
        #expect(Placement(fen: "9/8/8/8/8/8/8/8") == nil)
    }

    @Test func findsDifferences() {
        var other = Placement.start
        other[Square("e4")!] = other[Square("e2")!]
        other[Square("e2")!] = nil
        #expect(Placement.start.differences(to: other) == [Square("e2")!, Square("e4")!])
    }
}

@Suite struct NotationTests {
    @Test func pgnContainsTagsMovesAndComments() throws {
        let game = try play("e2e4 e7e5 g1f3")
        let pgn = PGN.write(game, tags: [("Event", "Training \"A\""), ("White", "Ich")], comments: [0: "gut"])
        #expect(pgn == """
        [Event "Training \\"A\\""]
        [White "Ich"]
        [Result "*"]

        1. e4 { gut } 1... e5 2. Nf3 *

        """)
    }

    @Test func germanDisplay() {
        #expect(GermanNotation.display("Nbxd7+") == "Sbxd7+")
        #expect(GermanNotation.display("a8=Q#") == "a8=D#")
        #expect(GermanNotation.display("O-O") == "O-O")
    }

    /// Rochaden, mehrdeutige Springer, En passant und Umwandlung mit Schach.
    @Test func refereedGameFromSAN() throws {
        let sans = "e4 d5 exd5 c6 dxc6 Nf6 cxb7 Nbd7 bxa8=Q Nb6 Qxa7 g6 Nf3 Bg7 Be2 O-O O-O Nfd5 h4 g5 hxg5 h5 gxh6".split(separator: " ").map(String.init)
        let game = try ChessGame(refereed: sans)
        #expect(game.moves.map(\.san) == sans && game.isRefereed)
        #expect(game.uciMoves[8] == "b7a8q" && game.uciMoves[15] == "e8g8" && game.uciMoves.last == "g5h6")
        #expect(throws: ChessGameError.illegalMove("Ke2")) { try ChessGame(refereed: ["e4", "e5", "Ke2", "Ke7", "Ke2"]) }
    }
}
