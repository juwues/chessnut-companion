import ChessDomain

/// Figuren, die jemand vom Brett genommen und noch nicht wieder hingestellt hat. Rechnet in Brettkoordinaten.
struct PiecesInHand: Sendable {
    struct Lifted: Hashable, Sendable {
        let piece: Piece
        let origin: Square
    }

    private var lifted: [Lifted] = []
    private var board: Placement?

    /// Um diese geht es gerade: die zuletzt angehobene.
    var latest: Lifted? { lifted.last }

    mutating func follow(_ new: Placement) {
        defer { board = new }
        guard let board else { return }
        let changed = board.differences(to: new)
        lifted += changed.compactMap { square in board[square].map { Lifted(piece: $0, origin: square) } }
        for piece in changed.compactMap({ new[$0] }) {
            if let index = lifted.lastIndex(where: { $0.piece == piece }) { lifted.remove(at: index) }
        }
    }

    /// Die letzte liegt jetzt neben dem Brett.
    mutating func putAside() { _ = lifted.popLast() }
    mutating func putAllAside() { lifted = [] }
}
