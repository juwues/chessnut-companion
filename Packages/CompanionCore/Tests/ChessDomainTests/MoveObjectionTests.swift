import Testing
import ChessDomain

private func sq(_ name: String) -> Square { Square(name)! }

/// Spec B3: Warum ein Zug nicht geht.
@Suite struct MoveObjectionTests {
    @Test(arguments: [
        // König
        ("4k3/8/8/8/8/8/8/3RK3 b - - 0 1", "e8d7", MoveObjection.kingIntoCheck(from: sq("d1"))),
        ("4k3/8/8/8/8/8/4R3/4K3 b - - 0 1", "e8e7", .kingIntoCheck(from: sq("e2"))),
        ("8/p7/8/3k4/8/3K4/8/8 w - - 0 1", "d3d4", .kingIntoCheck(from: sq("d5"))),
        // Der gedeckte Bauer ist tabu.
        ("4k3/8/8/2p5/3p4/4K3/8/8 w - - 0 1", "e3d4", .kingIntoCheck(from: sq("c5"))),
        ("4k3/8/8/8/1b6/8/8/R3K1N1 w - - 0 1", "g1f3", .staysInCheck(from: sq("b4"))),
        ("4r1k1/8/8/8/8/8/4N3/4K3 w - - 0 1", "e2c3", .exposesKing(to: sq("e8"))),
        ("4k3/8/8/8/7q/8/5P2/4K3 w - - 0 1", "f2f3", .exposesKing(to: sq("h4"))),
        // Beim Schlagen im Vorbeigehen verschwinden zwei Bauern aus der Reihe.
        ("4k3/8/8/K2pP2r/8/8/8/8 w - d6 0 1", "e5d6", .exposesKing(to: sq("h5"))),
        // Gangart
        ("4k3/p7/8/8/8/8/8/B3K3 w - - 0 1", "a1a4", .movement),
        ("4k3/8/8/8/8/8/8/R3K1N1 w - - 0 1", "g1g3", .movement),
        ("4k3/p7/8/8/8/8/8/4K3 w - - 0 1", "e1e4", .movement),
        ("4k3/8/8/8/8/P7/8/4K3 w - - 0 1", "a3a5", .movement),
        ("4k3/8/8/8/8/8/P7/4K3 w - - 0 1", "a2b3", .movement),
        ("4k3/8/8/8/p7/P7/8/4K3 w - - 0 1", "a3a4", .movement),
        ("4k3/8/8/8/8/P7/8/4K3 w - - 0 1", "a3a2", .movement),
        ("4k3/8/8/8/8/P7/8/R3K3 w - - 0 1", "a1a5", .blocked(by: sq("a3"))),
        ("4k3/8/8/8/8/n7/P7/4K3 w - - 0 1", "a2a4", .blocked(by: sq("a3"))),
        ("4k3/8/8/8/8/8/P7/4K3 b - - 0 1", "a2a4", .otherSideToMove),
        // Rochade
        ("r3k2r/8/8/8/1b6/8/8/R3K2R w KQkq - 0 1", "e1g1", .castling(.inCheck)),
        ("r3k2r/8/8/8/8/8/8/R3K2R w Qkq - 0 1", "e1g1", .castling(.hasMoved)),
        ("rn2k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1", "e8c8", .castling(.isBlocked)),
        ("3rk3/8/8/8/8/8/8/R3K2R w KQ - 0 1", "e1c1", .castling(.crosses(sq("d1")))),
        ("r3k2r/8/8/8/8/8/8/2R1K3 b kq - 0 1", "e8c8", .castling(.endsOn(sq("c8")))),
        ("4k3/p7/8/8/8/8/8/4K3 w - - 0 1", "e1g1", .movement),
    ] as [(String, String, MoveObjection)])
    func reasons(fen: String, uci: String, expected: MoveObjection) throws {
        let game = try #require(ChessGame(fen: fen)), move = try #require(ChessMove(uci: uci))
        #expect(game.objection(to: move) == expected)
    }

    /// Zu jedem Zug, den die Regeln erlauben, gibt es nichts zu sagen, zu jedem anderen auf ein Feld ohne eigene Figur genau einen Grund.
    @Test(arguments: [
        ChessGame.standardFEN,
        "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
        "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
        "r2q1rk1/pP1p2pp/Q4n2/bbp1p3/Np6/1B3NBn/pPPP1PPP/R3K2R b KQ - 0 1",
        "rnbqkb1r/ppp1pppp/5n2/1B1pP3/8/8/PPPP1PPP/RNBQK1NR b KQkq - 0 3",
        "rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3",
    ])
    func agreesWithTheRules(fen: String) throws {
        let game = try #require(ChessGame(fen: fen)), board = game.placement
        for (from, piece) in board.pieces {
            let legal = Set(game.legalMoves(from: from).map(\.to))
            for to in Square.allCases {
                let objection = game.objection(to: ChessMove(from: from, to: to))
                #expect((objection == nil) == (legal.contains(to) || board[to]?.side == piece.side), "\(from)\(to): \(String(describing: objection))")
            }
        }
    }

    @Test func stuckPieces() throws {
        let pinned = try #require(ChessGame(fen: "4r1k1/8/8/8/8/8/P3N3/4K3 w - - 0 1"))
        #expect(pinned.objection(toMoving: sq("e2")) == .exposesKing(to: sq("e8")))
        #expect(pinned.objection(toMoving: sq("a2")) == nil)
        let check = try #require(ChessGame(fen: "4k3/8/8/8/1b6/8/7P/R3K3 w - - 0 1"))
        #expect(check.objection(toMoving: sq("h2")) == .staysInCheck(from: sq("b4")))
        // Hinter den eigenen Bauern ist nichts zu erklären.
        #expect(ChessGame().objection(toMoving: sq("a1")) == nil)
    }

    @Test func nothingToSayAfterTheGame() throws {
        let mate = try ChessGame(moves: ["f2f3", "e7e5", "g2g4", "d8h4"].map { ChessMove(uci: $0)! })
        #expect(mate.objection(to: ChessMove(uci: "e1f2")!) == nil)
    }
}
