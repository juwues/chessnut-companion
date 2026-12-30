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

    /// Gegnerische Figuren, die die Figur auf `square` angreift.
    static func targets(from square: Square, in board: Placement) -> [Square] {
        guard let piece = board[square] else { return [] }
        return board.pieces.filter { $0.piece.side != piece.side && attacks(piece, from: square, to: $0.square, in: board) }.map(\.square)
    }

    /// Eigene Figuren, die die Figur auf `square` deckt.
    static func guarded(from square: Square, in board: Placement) -> [Square] {
        guard let piece = board[square] else { return [] }
        return board.pieces.filter { $0.piece.side == piece.side && $0.piece.kind != .king && attacks(piece, from: square, to: $0.square, in: board) }.map(\.square)
    }

    /// Figuren (ohne Bauern und König), die ungedeckt oder von einer billigeren Figur angegriffen sind, wertvollste zuerst.
    static func endangered(_ side: Side, in board: Placement) -> [Square] {
        board.pieces.filter { item in
            guard item.piece.side == side, item.piece.kind != .king, item.piece.kind != .pawn else { return false }
            let attackers = attackers(of: item.square, by: side.opposite, in: board)
            guard !attackers.isEmpty else { return false }
            let cheapest = attackers.compactMap { board[$0] }.filter { $0.kind != .king }.map { Motif.value($0.kind) }.min()
            return Self.attackers(of: item.square, by: side, in: board).isEmpty || (cheapest ?? 99) < Motif.value(item.piece.kind)
        }
        .sorted { Motif.value($0.piece.kind) > Motif.value($1.piece.kind) }
        .map(\.square)
    }

    /// Figuren, die nicht wegziehen dürfen, weil sie den eigenen König abschirmen.
    static func pinned(_ side: Side, in board: Placement) -> [(piece: Square, by: Square)] {
        guard let king = board.pieces.first(where: { $0.piece == Piece(side, .king) })?.square else { return [] }
        let checks = attackers(of: king, by: side.opposite, in: board)
        return board.pieces.filter { $0.piece.side == side && $0.piece.kind != .king }.compactMap { item in
            var open = board
            open[item.square] = nil
            return attackers(of: king, by: side.opposite, in: open).first { !checks.contains($0) }.map { (item.square, $0) }
        }
    }

    /// Kein gegnerischer Bauer kann diesen Bauern noch aufhalten oder schlagen.
    static func isPassed(_ square: Square, _ side: Side, in board: Placement) -> Bool {
        !board.pieces.contains { item in
            item.piece == Piece(side.opposite, .pawn) && abs(item.square.file - square.file) <= 1
                && (side == .white ? item.square.rank > square.rank : item.square.rank < square.rank)
        }
    }

    /// Felder, auf die eine Figur ziehen oder schlagen könnte: ein Maß für ihre Beweglichkeit.
    static func reach(from square: Square, in board: Placement) -> Int {
        guard let piece = board[square] else { return 0 }
        return Square.allCases.count { board[$0]?.side != piece.side && attacks(piece, from: square, to: $0, in: board) }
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
