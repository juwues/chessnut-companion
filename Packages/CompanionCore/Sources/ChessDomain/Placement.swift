/// Reine Figurenverteilung, also das erste FEN-Feld. Mehr kennt das Brett nicht.
public struct Placement: Hashable, Sendable {
    private var squares: [Piece?]

    public static let empty = Placement()
    public static let start = Placement(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR")!

    public init() { squares = Array(repeating: nil, count: 64) }

    /// Akzeptiert ein vollständiges FEN oder nur dessen erstes Feld.
    public init?(fen: String) {
        self.init()
        guard let field = fen.split(separator: " ").first else { return nil }
        let ranks = field.split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else { return nil }
        for (row, rank) in ranks.enumerated() {
            var file = 0
            for character in rank {
                if let gap = character.wholeNumberValue {
                    guard (1...8).contains(gap) else { return nil }
                    file += gap
                } else {
                    guard let piece = Piece(fenCharacter: character), let square = Square(file: file, rank: 7 - row) else { return nil }
                    self[square] = piece
                    file += 1
                }
            }
            guard file == 8 else { return nil }
        }
    }

    public subscript(square: Square) -> Piece? {
        get { squares[square.index] }
        set { squares[square.index] = newValue }
    }

    public var pieces: [(square: Square, piece: Piece)] {
        Square.allCases.compactMap { square in self[square].map { (square, $0) } }
    }

    public var fen: String {
        (0..<8).reversed().map { rank in
            var text = ""
            var gap = 0
            for file in 0..<8 {
                if let piece = squares[rank * 8 + file] {
                    if gap > 0 { text += String(gap); gap = 0 }
                    text.append(piece.fenCharacter)
                } else {
                    gap += 1
                }
            }
            return gap > 0 ? text + String(gap) : text
        }.joined(separator: "/")
    }

    /// Alle Felder, deren Inhalt sich unterscheidet.
    public func differences(to other: Placement) -> [Square] {
        Square.allCases.filter { self[$0] != other[$0] }
    }
}

/// Wie Figuren ziehen und schlagen, ohne Rücksicht auf den eigenen König.
extension Placement {
    public func king(of side: Side) -> Square? { pieces.first { $0.piece == Piece(side, .king) }?.square }

    public func attackers(of target: Square, by side: Side) -> [Square] {
        pieces.filter { $0.piece.side == side && attacks(from: $0.square, to: target) }.map(\.square)
    }

    /// Könnte die Figur auf `from` dort schlagen?
    public func attacks(from: Square, to: Square) -> Bool {
        guard let piece = self[from], from != to else { return false }
        let file = to.file - from.file, rank = to.rank - from.rank
        let straight = file == 0 || rank == 0
        let diagonal = abs(file) == abs(rank)
        return switch piece.kind {
        case .pawn: abs(file) == 1 && rank == piece.side.forward
        case .knight: abs(file * rank) == 2
        case .king: max(abs(file), abs(rank)) == 1
        case .bishop: diagonal && firstPiece(between: from, and: to) == nil
        case .rook: straight && firstPiece(between: from, and: to) == nil
        case .queen: (straight || diagonal) && firstPiece(between: from, and: to) == nil
        }
    }

    /// Zieht die Figur so, wenn auf dem Ziel keine eigene steht? Ohne Rochade.
    func canMove(from: Square, to: Square, enPassant: Square?) -> Bool {
        guard let piece = self[from], piece.kind == .pawn else { return attacks(from: from, to: to) }
        if from.file != to.file { return attacks(from: from, to: to) && (self[to] != nil || to == enPassant) }
        let steps = (to.rank - from.rank) * piece.side.forward
        return self[to] == nil && (steps == 1 || steps == 2 && isPawnHome(from, piece.side) && firstPiece(between: from, and: to) == nil)
    }

    /// Die Figur, die im Weg steht, wenn die auf `from` sonst dorthin käme.
    func blocker(from: Square, to: Square) -> Square? {
        guard let piece = self[from] else { return nil }
        let file = to.file - from.file, rank = to.rank - from.rank
        let straight = file == 0 || rank == 0, diagonal = abs(file) == abs(rank)
        let movesThere = switch piece.kind {
        case .bishop: diagonal
        case .rook: straight
        case .queen: straight || diagonal
        case .pawn: file == 0 && rank == 2 * piece.side.forward && isPawnHome(from, piece.side)
        case .knight, .king: false
        }
        return movesThere ? firstPiece(between: from, and: to) : nil
    }

    /// Nur für Felder auf einer Reihe, Linie oder Diagonale.
    func firstPiece(between start: Square, and end: Square) -> Square? {
        let file = (end.file - start.file).signum(), rank = (end.rank - start.rank).signum()
        var x = start.file + file, y = start.rank + rank
        while let square = Square(file: x, rank: y), square != end {
            if self[square] != nil { return square }
            x += file
            y += rank
        }
        return nil
    }

    private func isPawnHome(_ square: Square, _ side: Side) -> Bool { square.rank == (side == .white ? 1 : 6) }
}

private extension Side {
    var forward: Int { self == .white ? 1 : -1 }
}
