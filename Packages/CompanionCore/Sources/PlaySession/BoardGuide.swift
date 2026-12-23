import BoardLink
import ChessDomain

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

/// Sagt in einem Satz, was am echten Brett zu tun ist.
public enum BoardGuide {
    /// `nil`, wenn nichts zu tun ist.
    public static func text(for status: BoardSyncStatus, game: ChessGame) -> String? {
        switch status {
        case .inSync, .lifted: nil
        case .executeOpponentMove(let move): executeText(move, game: game)
        case .mismatch(let squares): mismatchText(squares, game: game)
        }
    }

    private static func executeText(_ move: ChessMove, game: ChessGame) -> String {
        guard let played = game.lastMove, played.move == move, let before = Placement(fen: played.fenBefore),
              let piece = before[move.from] else { return "Zieh \(move.from) nach \(move.to)" }
        if piece.kind == .king, abs(move.from.file - move.to.file) == 2 {
            return move.to.file == 6 ? "Führe die kurze Rochade aus" : "Führe die lange Rochade aus"
        }
        if let promotion = move.promotion {
            return "Zieh den Bauern nach \(move.to) und tausch ihn gegen \(accusative(promotion, article: "ein"))"
        }
        let verb = played.isCapture ? "schlägt auf" : "zieht nach"
        return "\(piece.kind.germanName) \(move.from) \(verb) \(move.to)"
    }

    private static func mismatchText(_ squares: [Square], game: ChessGame) -> String {
        if squares.count > 6 { return game.moves.isEmpty ? "Stell die Grundstellung auf" : "Stell die gezeigte Stellung auf" }
        let expected = game.placement
        // Fehlende Figuren zuerst, die helfen beim Zurückstellen am meisten.
        if let square = squares.first(where: { expected[$0] != nil }), let piece = expected[square] {
            let rest = squares.count - 1
            let start = "Auf \(square) gehört \(piece.kind == .queen ? "die" : "der") \(weak(piece))"
            return rest == 0 ? start : start + (rest == 1 ? ", dazu 1 weiteres Feld" : ", dazu \(rest) weitere Felder")
        }
        return "\(squares.map(\.name).joined(separator: ", ")) \(squares.count == 1 ? "muss" : "müssen") leer sein"
    }

    private static func weak(_ piece: Piece) -> String {
        (piece.side == .white ? "weiße " : "schwarze ") + piece.kind.germanName
    }

    private static func accusative(_ kind: PieceKind, article: String) -> String {
        article + (kind == .queen ? "e " : "en ") + kind.germanName
    }
}
