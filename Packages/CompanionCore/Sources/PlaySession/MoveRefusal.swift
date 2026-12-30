import ChessDomain

/// Warum ein Zug nicht geht, in Alltagssprache: erst der Grund, dann, was zu tun ist.
public struct MoveRefusal: Equatable, Sendable {
    public let title: String
    /// Erklärt die Überschrift, wo sie allein nicht reicht.
    public let reason: String?
    /// Wie das Brett wieder zur Partie passt.
    public let remedy: String

    /// `squares` sind die Felder, die am echten Brett deshalb nicht passen.
    public init?(_ move: ChessMove, squares: [Square] = [], in game: ChessGame) {
        guard let objection = game.objection(to: move) else { return nil }
        self.init(objection, move, squares, game)
    }

    /// Was auf dem Bildschirm zu sagen ist, wenn eine Figur nicht dorthin oder gar nicht ziehen darf. Wie Figuren ziehen,
    /// zeigen dort schon die Zielpunkte, deshalb geht es nur um den König.
    public init?(from: Square, to: Square?, in game: ChessGame) {
        let aimed = to.flatMap { game.objection(to: ChessMove(from: from, to: $0)) }.flatMap { $0.isAboutKing ? $0 : nil }
        guard let objection = aimed ?? game.objection(toMoving: from) else { return nil }
        self.init(objection, ChessMove(from: from, to: to ?? from), [], game)
    }

    private init?(_ objection: MoveObjection, _ move: ChessMove, _ squares: [Square], _ game: ChessGame) {
        let board = game.placement
        guard let piece = board[move.from] else { return nil }
        func subject(_ square: Square) -> String { board[square].map { "\($0.kind.nominative) auf \(square)" } ?? "\(square)" }

        switch objection {
        case .otherSideToMove:
            title = "\(piece.side.opposite == .white ? "Weiß" : "Schwarz") ist am Zug"
            reason = nil
        case .castling(let castling):
            title = "Rochade geht nicht"
            reason = switch castling {
            case .inCheck: "Im Schach darfst du nicht rochieren."
            case .hasMoved: "König oder Turm haben schon gezogen."
            case .isBlocked: "Zwischen König und Turm steht noch eine Figur."
            case .crosses(let square): "Der König würde über das bedrohte Feld \(square) ziehen."
            case .endsOn(let square): "Das Feld \(square) ist bedroht."
            }
        case .movement:
            title = "So zieht \(piece.kind.nominative.lowercasedFirst) nicht"
            reason = piece.kind.rule
        case .blocked(let square):
            title = "Der Weg ist versperrt"
            reason = board[square].map { "Auf \(square) steht \($0.kind == .queen ? "eine" : "ein") \($0.kind.germanName)." }
        case .kingIntoCheck(let attacker):
            title = "Auf \(move.to) wäre dein König im Schach"
            reason = "\(subject(attacker)) bedroht das Feld."
        case .staysInCheck(let attacker):
            title = "Dein König bleibt so im Schach"
            reason = "\(subject(attacker)) greift ihn an."
        case .exposesKing(let attacker):
            title = "So stünde dein König im Schach"
            reason = "\(piece.kind.nominative) schützt ihn vor \(board[attacker]?.kind.dative ?? "der Figur") auf \(attacker)."
        }

        var back = ["\(piece.kind.germanAccusative) zurück auf \(move.from)"]
        if let captured = board[move.to] { back.append("\(captured.accusative) auf \(move.to)") }
        if piece.kind == .king, let path = CastlingPath(move), squares.contains(path.rook) { back.append("den Turm auf \(path.rook)") }
        remedy = "Stell \(back.joined(separator: " und "))."
    }

    /// Ganz, für die große Uhr und zum Ansagen.
    public var text: String { "\(explanation) \(remedy)" }

    /// Ohne das Zurückstellen, das es auf dem Bildschirm nicht braucht.
    public var explanation: String { [title + ".", reason].compactMap(\.self).joined(separator: " ") }

    var detail: String { [reason, remedy].compactMap(\.self).joined(separator: " ") }
}

private extension PieceKind {
    var nominative: String { "\(self == .queen ? "Die" : "Der") \(germanName)" }
    var dative: String { self == .queen ? "der Dame" : self == .pawn ? "dem Bauern" : "dem \(germanName)" }

    /// Wie die Figur zieht, in einem Satz.
    var rule: String {
        switch self {
        case .king: "Er zieht nur ein Feld weit."
        case .queen: "Sie zieht gerade oder schräg."
        case .rook: "Er zieht nur gerade."
        case .bishop: "Er zieht nur schräg."
        case .knight: "Er springt zwei Felder gerade und eins zur Seite."
        case .pawn: "Er zieht ein Feld vor, beim ersten Mal auch zwei, und schlägt schräg."
        }
    }
}

private extension Piece {
    /// „den schwarzen Bauern“, „die weiße Dame“
    var accusative: String {
        let stem = side == .white ? "weiße" : "schwarze"
        return kind == .queen ? "die \(stem) Dame" : "den \(stem)n \(kind == .pawn ? "Bauern" : kind.germanName)"
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
