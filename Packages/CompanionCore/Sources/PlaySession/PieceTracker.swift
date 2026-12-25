import ChessDomain

/// Gibt Figuren über Stellungen hinweg feste Kennungen, damit sie auf dem Bildschirm gleiten statt springen.
public struct PieceTracker: Equatable, Sendable {
    public struct Token: Identifiable, Equatable, Sendable {
        public let id: Int
        public var piece: Piece
        public var square: Square
    }

    public private(set) var tokens: [Token] = []
    private var nextID = 0

    public init(_ placement: Placement) { update(to: placement) }

    /// Die Stellungen liegen weiter auseinander als ein, zwei Züge. Glitten dabei alle Figuren, sähe man nur Gewimmel.
    public func isJump(to placement: Placement) -> Bool {
        let gone = tokens.map(\.square).filter { placement[$0] == nil }
        return gone.count + placement.pieces.count { square, piece in !tokens.contains { $0.square == square && $0.piece == piece } } > 6
    }

    public mutating func update(to placement: Placement) {
        let isJump = isJump(to: placement)
        var kept: [Token] = [], loose: [Token] = []
        for token in tokens {
            if placement[token.square] == token.piece { kept.append(token) } else { loose.append(token) }
        }
        let occupied = Set(kept.map(\.square))
        for (square, piece) in placement.pieces where !occupied.contains(square) {
            let match = loose.firstIndex { $0.piece == piece }
                // Umwandlung und ihr Zurücknehmen
                ?? loose.firstIndex { $0.piece.side == piece.side && ($0.piece.kind == .pawn || piece.kind == .pawn) && abs($0.square.file - square.file) <= 1 }
            if let match, !isJump {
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
