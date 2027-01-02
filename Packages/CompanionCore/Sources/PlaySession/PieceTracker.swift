import ChessDomain

/// Gibt Figuren über Stellungen hinweg feste Kennungen, damit sie auf dem Bildschirm gleiten statt springen.
public struct PieceTracker: Equatable, Sendable {
    public struct Token: Identifiable, Equatable, Sendable {
        public let id: Int
        public var piece: Piece
        public var square: Square
        public var exchange: Exchange?
        /// Neben dem Brett, nicht zu sehen.
        public var isAway = false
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

    /// Zweiter Teil: Die neue Figur liegt neben dem Brett bereit. Sie ist ein eigener Gegenstand, nicht der verwandelte Bauer.
    public mutating func exchange(to placement: Placement) {
        guard let pawn = tokens.first(where: { $0.exchange == .leaves }) else { return }
        tokens.removeAll { $0.id == pawn.id }
        update(to: placement)
        guard let index = tokens.firstIndex(where: { $0.square == pawn.square }) else { return }
        tokens[index].exchange = .arrives
        tokens[index].isAway = true
        tokens.append(pawn)
        tokens.sort { $0.id < $1.id }
    }

    /// Dritter Teil, erst für den Bauern, dann für die neue Figur: Sie gehen und kommen.
    public mutating func move(_ part: Exchange) {
        for index in tokens.indices where tokens[index].exchange == part { tokens[index].isAway = part == .leaves }
    }

    /// Zum Schluss ist nur noch die neue Figur da, eine wie jede andere.
    public mutating func endExchange() {
        // Steht die neue Figur noch nicht bereit, geht auch der Bauer nicht: Er gleitet zurück, oder aus ihm wird die neue.
        if tokens.contains(where: { $0.exchange == .arrives }) { tokens.removeAll { $0.exchange == .leaves } }
        for index in tokens.indices { (tokens[index].exchange, tokens[index].isAway) = (nil, false) }
    }

    /// `keepsPieces`: Dieselben Figuren gehen auch bei einer ganz anderen Stellung auf ihre neuen Plätze, etwa für die Revanche.
    public mutating func update(to placement: Placement, keepsPieces: Bool = false) {
        endExchange()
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
