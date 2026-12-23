extension PieceKind {
    public var germanName: String {
        switch self {
        case .king: "König"
        case .queen: "Dame"
        case .rook: "Turm"
        case .bishop: "Läufer"
        case .knight: "Springer"
        case .pawn: "Bauer"
        }
    }
}

extension Piece {
    /// „weiße Dame“, „schwarzer Turm“
    public var germanName: String {
        let stem = side == .white ? "weiß" : "schwarz"
        return stem + (kind == .queen ? "e " : "er ") + kind.germanName
    }
}
