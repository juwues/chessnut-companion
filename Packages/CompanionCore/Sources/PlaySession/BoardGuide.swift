import BoardLink
import ChessDomain

/// Sagt in einem Satz, was am echten Brett zu tun ist.
public enum BoardGuide {
    /// `nil`, wenn nichts zu tun ist.
    public static func text(for status: BoardSyncStatus, game: ChessGame) -> String? {
        switch status {
        case .inSync, .lifted: nil
        case .executeOpponentMove(let move): executeText(move, game: game)
        case .mismatch(let squares): forbiddenCastling(squares, game: game) ?? mismatchText(squares, game: game)
        }
    }

    /// Anweisung, solange die Stellung einer begonnenen Partie aufgebaut wird. Es gibt immer etwas zu sagen.
    public static func setupText(for status: BoardSyncStatus, on board: Placement?, game: ChessGame) -> String {
        let wrong = board?.differences(to: game.placement).count ?? 0
        // Eine einzelne Figur lässt sich nennen, sonst zeigen die Felder, was fehlt.
        if wrong > 2 { return "Stell die gezeigte Stellung auf, noch \(wrong) Felder" }
        return text(for: status, game: game) ?? "Stell die gezeigte Stellung auf"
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
        // Das Startfeld bleibt drin: Am echten Brett sucht man die Figur, die man bewegen soll.
        let verb = MoveWording(played).captured.map { "schlägt \($0.germanAccusative) auf" } ?? "zieht nach"
        return "\(piece.kind.germanName) \(move.from) \(verb) \(move.to)"
    }

    /// Steht statt der Ausgangsfelder das Rochadebild auf dem Brett, hat der Nutzer rochiert. Nur bei verbotener Rochade.
    private static func forbiddenCastling(_ squares: [Square], game: ChessGame) -> String? {
        let side = game.sideToMove, rank = side == .white ? 0 : 7
        guard let kingHome = Square(file: 4, rank: rank), let short = castlingSquares(kingTo: 6, rank: rank),
              let long = castlingSquares(kingTo: 2, rank: rank), !game.isOver else { return nil }
        let isShort = Set(squares) == short.all
        guard isShort || Set(squares) == long.all else { return nil }
        let castling = isShort ? short : long
        guard game.placement[kingHome] == Piece(side, .king), game.placement[castling.rookHome] == Piece(side, .rook),
              !game.isLegal(ChessMove(from: kingHome, to: castling.kingTarget)) else { return nil }

        let rights = game.fen.split(separator: " ").dropFirst(2).first ?? "-"
        let right = Piece(side, isShort ? .king : .queen).fenCharacter
        let reason = if game.checkedKing != nil {
            "Im Schach darfst du nicht rochieren."
        } else if !rights.contains(right) {
            "Rochade geht nicht mehr, König oder Turm haben schon gezogen."
        } else if !game.isLegal(ChessMove(from: kingHome, to: castling.crossed)) {
            "Rochade geht nicht, der König würde über das bedrohte Feld \(castling.crossed) ziehen."
        } else {
            "Rochade geht nicht, \(castling.kingTarget) ist bedroht."
        }
        return reason + " Stell den König zurück auf \(kingHome) und den Turm auf \(castling.rookHome)."
    }

    private static func castlingSquares(kingTo file: Int, rank: Int)
        -> (all: Set<Square>, kingTarget: Square, crossed: Square, rookHome: Square)? {
        guard let home = Square(file: 4, rank: rank), let target = Square(file: file, rank: rank),
              let crossed = Square(file: (file + 4) / 2, rank: rank), let rook = Square(file: file == 6 ? 7 : 0, rank: rank) else { return nil }
        return ([home, target, crossed, rook], target, crossed, rook)
    }

    private static func mismatchText(_ squares: [Square], game: ChessGame) -> String {
        if squares.count > 6 { return game.placement == .start ? "Stell die Grundstellung auf" : "Stell die gezeigte Stellung auf" }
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
