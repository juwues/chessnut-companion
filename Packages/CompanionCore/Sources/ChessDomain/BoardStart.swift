/// Warum sich mit den Figuren auf dem Brett keine Partie beginnen lässt.
public enum PlacementProblem: Error, Hashable, Sendable {
    case missingKing(Side)
    case extraKing(Side)
    /// Hier müsste die Figur stehen, in die der Bauer umgewandelt wurde.
    case pawnOnEdge(Square)
    case tooManyPieces(Side)
    case bothInCheck
    /// Matt oder remis, egal wer am Zug ist.
    case over(GameOutcome)
}

extension Placement {
    /// Partien, die mit diesen Figuren beginnen können: eine je Seite, die am Zug sein kann, Weiß zuerst, nie leer.
    /// Was das Brett nicht weiß, gilt zugunsten der Spieler: Rochiert werden darf, solange König und Turm zu Hause stehen.
    public func startableGames() throws(PlacementProblem) -> [ChessGame] {
        for side in Side.allCases {
            switch pieces.count(where: { $0.piece == Piece(side, .king) }) {
            case 0: throw .missingKing(side)
            case 1: break
            default: throw .extraKing(side)
            }
        }
        if let pawn = pieces.first(where: { $0.piece.kind == .pawn && [0, 7].contains($0.square.rank) }) { throw .pawnOnEdge(pawn.square) }
        // Mehr verkraftet auch die Engine nicht.
        for side in Side.allCases where pieces.count(where: { $0.piece.side == side }) > 16 { throw .tooManyPieces(side) }

        let games = Side.allCases.compactMap { ChessGame(fen: "\(fen) \($0 == .white ? "w" : "b") \(castlingRights) - 0 1") }
        let checked = games.filter { $0.checkedKing != nil }
        guard checked.count < 2 else { throw .bothInCheck }
        // Wer nicht am Zug ist, darf nicht im Schach stehen.
        let legal = checked.isEmpty ? games : checked
        let open = legal.filter { !$0.isOver }
        if open.isEmpty, let outcome = legal.first?.outcome { throw .over(outcome) }
        return open
    }

    private var castlingRights: String {
        let rights = [("e1", "h1", "K"), ("e1", "a1", "Q"), ("e8", "h8", "k"), ("e8", "a8", "q")].filter { king, rook, _ in
            [king, rook].allSatisfy { name in Square(name).map { self[$0] == Placement.start[$0] } ?? false }
        }.map(\.2).joined()
        return rights.isEmpty ? "-" : rights
    }

    /// Ob die Figuren um 180° gedreht zur Beschriftung stehen, geschätzt an den Bauern: Weiße kommen von unten, schwarze von oben.
    /// `nil`, wenn sie zu wenig verraten.
    public var isUpsideDown: Bool? {
        guard let gap = pawnGap, abs(gap) >= 1 else { return nil }
        return gap < 0
    }

    /// Die Bauern lassen keinen vernünftigen Zweifel. Je weniger es sind, desto weiter müssen sie auseinanderstehen.
    public var showsDirection: Bool {
        guard let gap = pawnGap else { return false }
        let fewest = Side.allCases.map { pawnRanks($0).count }.min() ?? 0
        return abs(gap) * Double(fewest) >= 6
    }

    /// Umgedreht begänne eine andere, ebenso mögliche Partie, und die Bauern klären nicht, welche gemeint ist.
    /// Ohne Bauern ist es gleich, wie herum gespielt wird.
    public var couldBeTurned: Bool {
        guard !showsDirection, Side.allCases.contains(where: { !pawnRanks($0).isEmpty }) else { return false }
        return (try? rotated.startableGames()) != nil
    }

    private func pawnRanks(_ side: Side) -> [Int] { pieces.filter { $0.piece == Piece(side, .pawn) }.map(\.square.rank) }

    /// So viele Reihen stehen die schwarzen Bauern im Mittel über den weißen. `nil` bei weniger als zwei auf einer Seite.
    private var pawnGap: Double? {
        let ranks = [Side.black, .white].map(pawnRanks)
        guard ranks.allSatisfy({ $0.count >= 2 }) else { return nil }
        let heights = ranks.map { Double($0.reduce(0, +)) / Double($0.count) }
        return heights[0] - heights[1]
    }
}

extension Square {
    /// Dasselbe Feld bei um 180° gedrehtem Brett.
    public var rotated: Square { Square.allCases[63 - index] }
}

extension Placement {
    public var rotated: Placement {
        var result = Placement.empty
        for (square, piece) in pieces { result[square.rotated] = piece }
        return result
    }
}
