import Testing
@testable import ChessDomain

/// P16: aus einer Figurenverteilung eine Partie beginnen.
@Suite struct BoardStartTests {
    private func fens(_ placement: String) throws -> [String] {
        try #require(Placement(fen: placement)).startableGames().map(\.startFEN)
    }

    private func problem(_ placement: String) throws -> PlacementProblem? {
        let placement = try #require(Placement(fen: placement))
        do {
            _ = try placement.startableGames()
            return nil
        } catch { return error }
    }

    @Test func bothSidesCanBeToMove() throws {
        #expect(try fens("4k3/8/8/8/8/8/4P3/4K3") == ["4k3/8/8/8/8/8/4P3/4K3 w - - 0 1", "4k3/8/8/8/8/8/4P3/4K3 b - - 0 1"])
        #expect(try Placement.start.startableGames().first?.startFEN == ChessGame.standardFEN)
    }

    @Test func castlingIsPossibleWhileKingAndRookAreAtHome() throws {
        #expect(try fens("r3k2r/8/8/8/8/8/8/R3K1R1").first == "r3k2r/8/8/8/8/8/8/R3K1R1 w Qkq - 0 1")
        #expect(try fens("r3k2r/8/8/8/8/8/8/R4RK1").first?.contains(" kq ") == true)
    }

    /// Wer im Schach steht, muss am Zug sein.
    @Test func checkDecidesWhoIsToMove() throws {
        let games = try #require(Placement(fen: "4k3/8/8/8/8/8/4R3/4K3")).startableGames()
        #expect(games.map(\.sideToMove) == [.black])
        #expect(games.first?.checkedKing == Square("e8"))
    }

    /// Schwarz wäre patt, Weiß kann ziehen.
    @Test func sideWithoutMovesCannotBeToMove() throws {
        #expect(try #require(Placement(fen: "k7/8/1Q6/8/8/8/8/4K3")).startableGames().map(\.sideToMove) == [.white])
    }

    @Test func namesWhatIsWrong() throws {
        #expect(try problem("8/8/8/8/8/8/4P3/4K3") == .missingKing(.black))
        #expect(try problem("4k3/8/8/8/8/8/4K3/4K3") == .extraKing(.white))
        #expect(try problem("P3k3/8/8/8/8/8/8/4K3") == .pawnOnEdge(#require(Square("a8"))))
        #expect(try problem("4k3/8/8/8/8/8/8/p3K3") == .pawnOnEdge(#require(Square("a1"))))
        #expect(try problem("4k3/8/8/8/8/QQQ5/PPPPPPPP/RNBQKBNR") == .tooManyPieces(.white))
        #expect(try problem("4k3/4R3/8/8/8/8/4r3/4K3") == .bothInCheck)
        #expect(try problem("8/8/8/3kK3/8/8/8/R7") == .bothInCheck)
        #expect(try problem("4k3/8/8/8/8/8/8/4K3") == .over(.draw(.insufficientMaterial)))
        #expect(try problem("R5k1/5ppp/8/8/8/8/8/6K1") == .over(.win(.white, .checkmate)))
        #expect(try problem("8/8/8/8/8/8/8/8") == .missingKing(.white))
    }

    @Test func pawnsShowWhichWayTheBoardIsTurned() throws {
        #expect(Placement.start.isUpsideDown == false)
        #expect(Placement.start.rotated.isUpsideDown == true)
        let middlegame = try #require(Placement(fen: "r4rk1/pp3ppp/2p5/3pP3/3P4/2N5/PP3PPP/R4RK1"))
        #expect(middlegame.isUpsideDown == false)
        #expect(middlegame.rotated.isUpsideDown == true)
        // Ohne Bauern oder kurz vor der Umwandlung lässt es sich nicht sagen.
        #expect(try #require(Placement(fen: "4k3/8/8/8/8/8/4R3/4K3")).isUpsideDown == nil)
        #expect(try #require(Placement(fen: "4k3/P7/8/8/8/8/7p/4K3")).isUpsideDown == nil)
    }
}
