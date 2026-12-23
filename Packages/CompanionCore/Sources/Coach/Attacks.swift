import ChessDomain

/// Angriffe auf ein Feld. Fesselungen bleiben unberücksichtigt.
enum Attacks {
    static func attackers(of target: Square, by side: Side, in board: Placement) -> [Square] {
        board.pieces.filter { $0.piece.side == side && attacks($0.piece, from: $0.square, to: target, in: board) }
            .map(\.square)
    }

    /// Angegriffene Figuren ohne Deckung (ohne König).
    static func hanging(_ side: Side, in board: Placement) -> [Square] {
        board.pieces.filter {
            $0.piece.side == side && $0.piece.kind != .king
                && !attackers(of: $0.square, by: side.opposite, in: board).isEmpty
                && attackers(of: $0.square, by: side, in: board).isEmpty
        }.map(\.square)
    }

    private static func attacks(_ piece: Piece, from: Square, to: Square, in board: Placement) -> Bool {
        let file = to.file - from.file, rank = to.rank - from.rank
        guard file != 0 || rank != 0 else { return false }
        let straight = file == 0 || rank == 0
        let diagonal = abs(file) == abs(rank)
        switch piece.kind {
        case .pawn: return abs(file) == 1 && rank == (piece.side == .white ? 1 : -1)
        case .knight: return abs(file * rank) == 2
        case .king: return max(abs(file), abs(rank)) == 1
        case .bishop: return diagonal && isClear(from, to, board)
        case .rook: return straight && isClear(from, to, board)
        case .queen: return (straight || diagonal) && isClear(from, to, board)
        }
    }

    private static func isClear(_ from: Square, _ to: Square, _ board: Placement) -> Bool {
        let file = (to.file - from.file).signum(), rank = (to.rank - from.rank).signum()
        var x = from.file + file, y = from.rank + rank
        while let square = Square(file: x, rank: y), square != to {
            if board[square] != nil { return false }
            x += file
            y += rank
        }
        return true
    }
}
