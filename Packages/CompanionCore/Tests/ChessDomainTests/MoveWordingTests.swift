import Testing
@testable import ChessDomain

@Suite struct MoveWordingTests {
    private func wording(_ uci: String, _ fen: String = ChessGame.standardFEN) throws -> MoveWording {
        let move = try #require(ChessMove(uci: uci))
        return try #require(MoveWording(move, fen: fen))
    }

    @Test func quietMoveNamesPieceAndTarget() throws {
        let move = try wording("g1f3")
        #expect(move.piece == Piece(.white, .knight))
        #expect(move.captured == nil)
        #expect(move.text == "Springer nach f3")
        #expect(move.short == "Springer zieht")
        #expect(move.step == "nach f3")
        #expect(move.notation == "Sf3")
    }

    @Test func captureNamesBothPieces() throws {
        let move = try wording("f3b7", "r3k3/1q6/8/8/8/5B2/8/4K3 w - - 0 1")
        #expect(move.captured == .queen)
        #expect(move.text == "Läufer schlägt die Dame auf b7")
        #expect(move.short == "Läufer schlägt die Dame")
        #expect(move.step == "schlägt b7")
        #expect(move.notation == "Lxb7")
    }

    @Test func enPassantCapturesPawn() throws {
        let move = try wording("e5d6", "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1")
        #expect(move.captured == .pawn)
        #expect(move.text == "Bauer schlägt den Bauern auf d6")
    }

    @Test func castling() throws {
        let fen = "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"
        #expect(try wording("e1g1", fen).text == "Kurze Rochade")
        #expect(try wording("e1c1", fen).text == "Lange Rochade")
        #expect(try wording("e1c1", fen).short == "Lange Rochade")
        #expect(try wording("e1c1", fen).step == "Rochade")
        #expect(try wording("e1c1", fen).notation == "O-O-O")
    }

    @Test func promotion() throws {
        let fen = "3r3k/4P3/8/8/8/8/8/4K3 w - - 0 1"
        #expect(try wording("e7e8q", fen).text == "Bauer nach e8, wird zur Dame")
        #expect(try wording("e7d8n", fen).text == "Bauer schlägt den Turm auf d8, wird zum Springer")
        #expect(try wording("e7d8n", fen).notation == "exd8=S")
    }

    /// Können zwei gleiche Figuren hin, muss klar sein, welche gemeint ist.
    @Test func ambiguousPieceNamesOrigin() throws {
        let quiet = "4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1"
        #expect(try wording("b1d2", quiet).text == "Springer von b1 nach d2")
        let capture = "4k3/8/8/8/8/5N2/3r4/1N2K3 w - - 0 1"
        #expect(try wording("b1d2", capture).text == "Springer von b1 schlägt den Turm auf d2")
    }

    @Test func checkAndMateAreSeparate() throws {
        let game = try ChessGame(moves: ["f2f3", "e7e5", "g2g4", "d8h4"].compactMap { ChessMove(uci: $0) })
        let last = try #require(game.lastMove)
        let mate = MoveWording(last)
        #expect(mate.text == "Dame nach h4")
        #expect(mate.isCheckmate)
        #expect(!mate.isCheck)
    }

    @Test func playedMoveMatchesSamePositionLookup() throws {
        let game = try ChessGame(moves: ["e2e4", "d7d5", "e4d5"].compactMap { ChessMove(uci: $0) })
        let played = try #require(game.lastMove)
        #expect(MoveWording(played) == MoveWording(played.move, fen: played.fenBefore))
        #expect(MoveWording(played).text == "Bauer schlägt den Bauern auf d5")
    }

    /// Nach einer Aufgabe ist die Partie vorbei, Alternativen zur Stellung muss man trotzdem nennen können.
    @Test func worksInFinishedGame() throws {
        var game = ChessGame()
        game.resign(.white)
        let legal = try #require(ChessMove(uci: "e2e4")), illegal = try #require(ChessMove(uci: "e2e5"))
        #expect(MoveWording(legal, in: game)?.text == "Bauer nach e4")
        #expect(MoveWording(illegal, in: game) == nil)
    }
}
