/// Warum ein Zug nicht erlaubt ist. Felder sind die der aktuellen Stellung.
public enum MoveObjection: Hashable, Sendable {
    public enum Castling: Hashable, Sendable {
        case inCheck, hasMoved, isBlocked
        case crosses(Square), endsOn(Square)
    }

    case otherSideToMove
    case castling(Castling)
    /// So zieht diese Figur nicht.
    case movement
    case blocked(by: Square)
    /// Der König zöge auf ein bedrohtes Feld.
    case kingIntoCheck(from: Square)
    /// Der König steht schon im Schach, und der Zug ändert daran nichts.
    case staysInCheck(from: Square)
    /// Die Figur schützt den König, ohne sie stünde er im Schach.
    case exposesKing(to: Square)

    /// Der Figur sieht man es nicht an, denn sie zöge sonst so.
    public var isAboutKing: Bool {
        switch self {
        case .castling, .kingIntoCheck, .staysInCheck, .exposesKing: true
        case .otherSideToMove, .movement, .blocked: false
        }
    }
}

extension ChessGame {
    /// `nil`, wenn der Zug erlaubt ist oder gar keiner wäre: leeres Startfeld, eigene Figur auf dem Ziel, Partie zu Ende.
    public func objection(to move: ChessMove) -> MoveObjection? {
        let board = placement
        guard !isOver, let piece = board[move.from], board[move.to]?.side != piece.side else { return nil }
        guard piece.side == sideToMove else { return .otherSideToMove }
        guard !legalMoves(from: move.from).contains(where: { $0.to == move.to }) else { return nil }
        if let castling = castlingObjection(to: move, on: board) { return .castling(castling) }

        let enPassant = fen.split(separator: " ").dropFirst(3).first.flatMap { Square(String($0)) }
        guard board.canMove(from: move.from, to: move.to, enPassant: enPassant) else {
            return board.blocker(from: move.from, to: move.to).map { .blocked(by: $0) } ?? .movement
        }
        var after = board
        after[move.to] = piece
        after[move.from] = nil
        if piece.kind == .pawn, move.to == enPassant, let victim = Square(file: move.to.file, rank: move.from.rank) { after[victim] = nil }
        guard let king = after.king(of: piece.side), let attacker = after.attackers(of: king, by: piece.side.opposite).first else { return nil }
        if piece.kind == .king { return .kingIntoCheck(from: attacker) }
        return checkedKing == nil ? .exposesKing(to: attacker) : .staysInCheck(from: attacker)
    }

    /// Warum diese Figur festhängt, obwohl sie so ziehen könnte: Ohne sie stünde der König im Schach, oder er steht schon darin.
    public func objection(toMoving square: Square) -> MoveObjection? {
        guard placement[square]?.kind != .king, legalMoves(from: square).isEmpty else { return nil }
        return Square.allCases.lazy.compactMap { objection(to: ChessMove(from: square, to: $0)) }.first { $0.isAboutKing }
    }

    /// `nil`, wenn es keine Rochade wäre.
    private func castlingObjection(to move: ChessMove, on board: Placement) -> MoveObjection.Castling? {
        let side = sideToMove
        guard let path = CastlingPath(move), board[path.king] == Piece(side, .king), board[path.rook] == Piece(side, .rook),
              path.king.rank == (side == .white ? 0 : 7) else { return nil }
        let rights = fen.split(separator: " ").dropFirst(2).first ?? "-"
        if checkedKing != nil { return .inCheck }
        if !rights.contains(Piece(side, path.isShort ? .king : .queen).fenCharacter) { return .hasMoved }
        if board.firstPiece(between: path.king, and: path.rook) != nil { return .isBlocked }
        return board.attackers(of: path.rookTarget, by: side.opposite).isEmpty ? .endsOn(path.kingTarget) : .crosses(path.rookTarget)
    }
}

/// Die Felder einer Rochade, abgelesen am Zug des Königs.
public struct CastlingPath: Hashable, Sendable {
    public let king: Square, kingTarget: Square, rook: Square, rookTarget: Square

    /// `nil`, wenn der Zug nicht zwei Felder zur Seite führt, vom Platz des Königs in der e-Linie aus. Welche Figuren dort stehen, zählt nicht.
    public init?(_ move: ChessMove) {
        guard move.from.file == 4, abs(move.to.file - 4) == 2, move.from.rank == move.to.rank, [0, 7].contains(move.from.rank),
              let rook = Square(file: move.to.file == 6 ? 7 : 0, rank: move.from.rank),
              let rookTarget = Square(file: (move.to.file + 4) / 2, rank: move.from.rank) else { return nil }
        (king, kingTarget, self.rook, self.rookTarget) = (move.from, move.to, rook, rookTarget)
    }

    public var isShort: Bool { kingTarget.file == 6 }
    public var squares: Set<Square> { [king, kingTarget, rook, rookTarget] }
}
