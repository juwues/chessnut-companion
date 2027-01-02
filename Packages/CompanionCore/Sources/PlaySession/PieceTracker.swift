import ChessDomain

/// Gibt Figuren über Stellungen hinweg feste Kennungen, damit sie auf dem Bildschirm gleiten statt springen.
public struct PieceTracker: Equatable, Sendable {
    public struct Token: Identifiable, Equatable, Sendable {
        public let id: Int
        public var piece: Piece
        public var square: Square
        public var exchange: Exchange?
    }

    /// Bei einer Umwandlung geht der Bauer vom Brett, und eine andere Figur kommt an seine Stelle.
    public enum Exchange: Sendable { case leaves, arrives }

    public private(set) var tokens: [Token] = []
    private var nextID = 0

    public init(_ placement: Placement) { update(to: placement) }

    /// Mehr anders als nach einem Zug. Glitten dabei mehrere Figuren zugleich, sähe man nur Gewimmel.
    public func isJump(to placement: Placement) -> Bool {
        let left = tokens.count { placement[$0.square] == nil }
        let arrived = placement.pieces.filter { square, piece in !tokens.contains { $0.square == square && $0.piece == piece } }.map(\.piece)
        // Ein Zug ändert höchstens drei Felder, nur die Rochade vier.
        guard left + arrived.count > 3 else { return false }
        let isCastling = left == 2 && Set(arrived.map(\.kind)) == [.king, .rook] && Set(arrived.map(\.side)).count == 1
        return !isCastling
    }

    /// Erster Teil einer Umwandlung: Der Bauer zieht und steht als Bauer auf seinem letzten Feld. Danach folgt `exchange(to:)`.
    /// Falsch, wenn es keine ist. Dann ändert sich nichts.
    public mutating func advancePawn(to placement: Placement) -> Bool {
        let arrived = placement.pieces.filter { square, piece in !tokens.contains { $0.square == square && $0.piece == piece } }
        guard arrived.count == 1, let (target, piece) = arrived.first, piece.kind != .pawn, [0, 7].contains(target.rank),
              let pawn = tokens.first(where: { $0.piece == Piece(piece.side, .pawn) && placement[$0.square] == nil && abs($0.square.file - target.file) <= 1 && abs($0.square.rank - target.rank) == 1 })
        else { return false }
        tokens.removeAll { $0.square == target }
        guard let index = tokens.firstIndex(where: { $0.id == pawn.id }) else { return false }
        tokens[index].square = target
        tokens[index].exchange = .leaves
        return true
    }

    /// Zweiter Teil: Die neue Figur ist ein eigener Gegenstand, nicht der verwandelte Bauer.
    public mutating func exchange(to placement: Placement) {
        guard let pawn = tokens.first(where: { $0.exchange == .leaves }) else { return }
        tokens.removeAll { $0.id == pawn.id }
        update(to: placement)
        if let index = tokens.firstIndex(where: { $0.square == pawn.square }) { tokens[index].exchange = .arrives }
    }

    /// `keepsPieces`: Dieselben Figuren gehen auch bei einer ganz anderen Stellung auf ihre neuen Plätze, etwa für die Revanche.
    public mutating func update(to placement: Placement, keepsPieces: Bool = false) {
        let isJump = isJump(to: placement)
        var kept: [Token] = [], loose: [Token] = []
        for token in tokens {
            if placement[token.square] == token.piece { kept.append(token) } else { loose.append(token) }
        }
        let occupied = Set(kept.map(\.square))
        for (square, piece) in placement.pieces where !occupied.contains(square) {
            let match = loose.firstIndex { $0.piece == piece }
                // Umwandlung und ihr Zurücknehmen
                ?? loose.firstIndex { !isJump && $0.piece.side == piece.side && ($0.piece.kind == .pawn || piece.kind == .pawn) && abs($0.square.file - square.file) <= 1 }
            if let match, !isJump || keepsPieces {
                var token = loose.remove(at: match)
                token.piece = piece
                token.square = square
                token.exchange = nil
                kept.append(token)
            } else {
                kept.append(Token(id: nextID, piece: piece, square: square))
                nextID += 1
            }
        }
        // Feste Reihenfolge, sonst baut SwiftUI die Ebenen neu auf.
        tokens = kept.sorted { $0.id < $1.id }
    }
}
