import BoardLink
import ChessDomain

/// Was am echten Brett zu tun ist, für die große Anzeige: das Wichtigste auf Armlänge lesbar, dazu ein Satz.
public struct BoardTask: Equatable, Sendable {
    public let title: String
    public let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }
}

/// Sagt, was am echten Brett zu tun ist: in einem Satz oder als `BoardTask`.
public enum BoardGuide {
    /// `nil`, wenn nichts zu tun ist.
    public static func text(for status: BoardSyncStatus, game: ChessGame) -> String? {
        switch status {
        case .inSync, .lifted: nil
        case .executeOpponentMove(let move): executeText(move, game: game)
        case .mismatch(let squares):
            forbiddenCastling(squares, game: game).map { "\($0.reason) \($0.remedy)" }
                ?? missingRook(squares, game: game).map { "Zur Rochade fehlt noch der Turm: \($0.from) nach \($0.to)" }
                ?? mismatchText(squares, game: game)
        case .placing(let piece, _, let goal): goal.map { belongs(piece, on: $0) } ?? "\(named(piece)) kommt weg"
        }
    }

    /// `nil`, wenn nichts zu tun ist.
    public static func task(for status: BoardSyncStatus, game: ChessGame) -> BoardTask? {
        switch status {
        case .inSync, .lifted: nil
        case .executeOpponentMove(let move): executeTask(move, game: game)
        case .mismatch(let squares): mismatchTask(squares, game: game)
        case .placing(let piece, _, let goal?): BoardTask(belongs(piece, on: goal), "Das Feld blinkt.")
        case .placing(let piece, _, nil):
            BoardTask("\(named(piece)) kommt weg", "Leg \(piece.kind == .queen ? "sie" : "ihn") neben das Brett.")
        }
    }

    /// Anweisung, solange die Stellung einer begonnenen Partie aufgebaut wird. Es gibt immer etwas zu sagen.
    public static func setupText(for status: BoardSyncStatus, on board: Placement?, game: ChessGame) -> String {
        let wrong = board?.differences(to: game.placement).count ?? 0
        // Eine einzelne Figur lässt sich nennen, sonst zeigen die Felder, was fehlt.
        if wrong > 2, !status.isPlacing { return "Stell die gezeigte Stellung auf, noch \(wrong) Felder" }
        return text(for: status, game: game) ?? "Stell die gezeigte Stellung auf"
    }

    public static func setupTask(for status: BoardSyncStatus, on board: Placement?, game: ChessGame) -> BoardTask {
        let wrong = board?.differences(to: game.placement).count ?? 0
        // „Brett aufstellen“ steht schon in der Kopfleiste, deshalb sagt die Überschrift gleich, was fehlt.
        if wrong > 2, !status.isPlacing { return BoardTask("Noch \(wrong) Felder stimmen nicht", "Sie leuchten auf deinem Brett.") }
        return task(for: status, game: game) ?? BoardTask("Stell die gezeigte Stellung auf", unsettled)
    }

    private static let unsettled = "Leuchtende Felder stimmen noch nicht."

    /// Beide Felder stehen in der Überschrift: Am echten Brett sucht man zuerst die Figur, die man bewegen soll.
    private static func executeTask(_ move: ChessMove, game: ChessGame) -> BoardTask {
        let lit = "Die Felder leuchten."
        guard let played = game.lastMove, played.move == move else { return BoardTask("\(move.from) nach \(move.to)", lit) }
        let wording = MoveWording(played)
        let kind = wording.piece.kind
        var steps: [String] = []
        if wording.isCheckmate { steps.append("Das ist Schachmatt.") } else if wording.isCheck { steps.append("Das ist Schach.") }
        if kind == .king, abs(move.from.file - move.to.file) == 2 {
            let rook = Square(file: (move.from.file + move.to.file) / 2, rank: move.to.rank)
            steps.append("König nach \(move.to), Turm nach \(rook.map(\.name) ?? "").")
            return BoardTask(wording.text, (steps + [lit]).joined(separator: " "))
        }
        let own = "\(kind.germanName) \(move.from)"
        if let captured = wording.captured {
            // Beim En passant steht der geschlagene Bauer neben dem Ziel.
            let isEnPassant = Placement(fen: played.fenBefore)?[move.to] == nil
            let victim = isEnPassant ? Square(file: move.to.file, rank: move.from.rank) ?? move.to : move.to
            let removal = "Nimm \(captured.germanAccusative) auf \(victim) vom Brett"
            steps += move.promotion.map { ["\(removal) und tausch den Bauern gegen \(accusative($0, article: "ein"))."] } ?? ["\(removal).", lit]
            return BoardTask("\(own) schlägt \(move.to)", steps.joined(separator: " "))
        }
        steps += move.promotion.map { ["Tausch ihn dort gegen \(accusative($0, article: "ein")).", lit] }
            ?? ["Zieh \(kind == .queen ? "sie" : "ihn") nach, die Felder leuchten."]
        return BoardTask("\(own) nach \(move.to)", steps.joined(separator: " "))
    }

    private static func mismatchTask(_ squares: [Square], game: ChessGame) -> BoardTask {
        if let castling = forbiddenCastling(squares, game: game) { return BoardTask("Rochade geht nicht", "\(castling.shortReason) \(castling.remedy)") }
        if let rook = missingRook(squares, game: game) { return BoardTask("Turm \(rook.from) nach \(rook.to)", "Dann ist die Rochade fertig. Die Felder leuchten.") }
        if squares.count > 6 { return BoardTask(mismatchText(squares, game: game), unsettled) }
        guard let missing = missingPiece(squares, game: game) else {
            return BoardTask(mismatchText(squares, game: game), squares.count == 1 ? "Das Feld leuchtet." : "Die Felder leuchten.")
        }
        // Eine Zeile, sonst rückt das Brett beim Aufstellen hin und her.
        let detail = switch squares.count - 1 {
        case 0: "Das Feld leuchtet."
        case 1: "Ein weiteres Feld leuchtet auch."
        case let rest: "\(rest) weitere Felder leuchten auch."
        }
        return BoardTask(missing, detail)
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

    /// Der König hat schon rochiert, nur der Turm fehlt noch.
    private static func missingRook(_ squares: [Square], game: ChessGame) -> (from: Square, to: Square)? {
        let rank = game.sideToMove == .white ? 0 : 7
        guard let kingHome = Square(file: 4, rank: rank), game.placement[kingHome] == Piece(game.sideToMove, .king) else { return nil }
        for file in [6, 2] {
            guard let castling = castlingSquares(kingTo: file, rank: rank), Set(squares) == [castling.rookHome, castling.crossed],
                  game.isLegal(ChessMove(from: kingHome, to: castling.kingTarget)) else { continue }
            return (castling.rookHome, castling.crossed)
        }
        return nil
    }

    /// Steht statt der Ausgangsfelder das Rochadebild auf dem Brett, hat der Nutzer rochiert. Nur bei verbotener Rochade.
    private static func forbiddenCastling(_ squares: [Square], game: ChessGame) -> (reason: String, shortReason: String, remedy: String)? {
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
        // Kurz, wo „Rochade geht nicht“ schon darüber steht.
        let (reason, shortReason) = if game.checkedKing != nil {
            ("Im Schach darfst du nicht rochieren.", "Im Schach darfst du nicht rochieren.")
        } else if !rights.contains(right) {
            ("Rochade geht nicht mehr, König oder Turm haben schon gezogen.", "König oder Turm haben schon gezogen.")
        } else if !game.isLegal(ChessMove(from: kingHome, to: castling.crossed)) {
            ("Rochade geht nicht, der König würde über das bedrohte Feld \(castling.crossed) ziehen.",
             "Der König würde über das bedrohte Feld \(castling.crossed) ziehen.")
        } else {
            ("Rochade geht nicht, \(castling.kingTarget) ist bedroht.", "Das Feld \(castling.kingTarget) ist bedroht.")
        }
        return (reason, shortReason, "Stell den König zurück auf \(kingHome) und den Turm auf \(castling.rookHome).")
    }

    private static func castlingSquares(kingTo file: Int, rank: Int)
        -> (all: Set<Square>, kingTarget: Square, crossed: Square, rookHome: Square)? {
        guard let home = Square(file: 4, rank: rank), let target = Square(file: file, rank: rank),
              let crossed = Square(file: (file + 4) / 2, rank: rank), let rook = Square(file: file == 6 ? 7 : 0, rank: rank) else { return nil }
        return ([home, target, crossed, rook], target, crossed, rook)
    }

    private static func mismatchText(_ squares: [Square], game: ChessGame) -> String {
        if squares.count > 6 { return game.placement == .start ? "Stell die Grundstellung auf" : "Stell die gezeigte Stellung auf" }
        if let start = missingPiece(squares, game: game) {
            let rest = squares.count - 1
            return rest == 0 ? start : start + (rest == 1 ? ", dazu 1 weiteres Feld" : ", dazu \(rest) weitere Felder")
        }
        return "\(squares.map(\.name).joined(separator: ", ")) \(squares.count == 1 ? "muss" : "müssen") leer sein"
    }

    /// Fehlende Figuren zuerst, die helfen beim Zurückstellen am meisten.
    private static func missingPiece(_ squares: [Square], game: ChessGame) -> String? {
        let expected = game.placement
        guard let square = squares.first(where: { expected[$0] != nil }), let piece = expected[square] else { return nil }
        return belongs(piece, on: square)
    }

    private static func belongs(_ piece: Piece, on square: Square) -> String {
        "Auf \(square) gehört \(piece.kind == .queen ? "die" : "der") \(weak(piece))"
    }

    private static func named(_ piece: Piece) -> String { "\(piece.kind == .queen ? "Die" : "Der") \(weak(piece))" }

    private static func weak(_ piece: Piece) -> String {
        (piece.side == .white ? "weiße " : "schwarze ") + piece.kind.germanName
    }

    private static func accusative(_ kind: PieceKind, article: String) -> String {
        article + (kind == .queen ? "e " : "en ") + kind.germanName
    }
}

private extension BoardSyncStatus {
    var isPlacing: Bool { if case .placing = self { true } else { false } }
}
