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
