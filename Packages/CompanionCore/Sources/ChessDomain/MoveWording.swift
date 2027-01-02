/// Ein Zug in Alltagssprache. Das Kürzel steht getrennt, damit es höchstens als Zweitinfo erscheint.
public struct MoveWording: Hashable, Sendable {
    public let piece: Piece
    public let captured: PieceKind?
    /// „Springer nach f3“, „Dame schlägt den Turm auf d8“, „Kurze Rochade“
    public let text: String
    /// Ohne Felder, für Sätze ohne Brett daneben: „Dame schlägt den Turm“
    public let short: String
    /// Neben dem Bild der Figur genügt, was sie tut: „nach f3“, „schlägt d8“, „b1 nach d2“, „Rochade“
    public let step: String
    /// Deutsches Kürzel: „Dxd8“
    public let notation: String
    public let origin: Square
    /// Mehrere gleiche Figuren können auf das Ziel, deshalb gehört das Startfeld dazu.
    public let namesOrigin: Bool

    public var isCheck: Bool { notation.hasSuffix("+") }
    public var isCheckmate: Bool { notation.hasSuffix("#") }

    public init(_ played: PlayedMove) {
        let move = played.move
        let before = Placement(fen: played.fenBefore) ?? .empty
        let piece = before[move.from] ?? Piece(played.side, .pawn)
        // Beim En passant ist das Zielfeld leer.
        let captured = played.isCapture ? before[move.to]?.kind ?? .pawn : nil
        self.piece = piece
        self.captured = captured
        origin = move.from
        notation = GermanNotation.display(played.san)

        if piece.kind == .king, abs(move.from.file - move.to.file) == 2 {
            text = move.to.file == 6 ? "Kurze Rochade" : "Lange Rochade"
            short = text
            step = "Rochade"
            namesOrigin = false
            return
        }
        let name = piece.kind.germanName
        namesOrigin = Self.namesOrigin(played.san, piece.kind)
        let subject = namesOrigin ? "\(name) von \(move.from)" : name
        step = (namesOrigin ? "\(move.from) " : "") + "\(captured == nil ? "nach" : "schlägt") \(move.to)"
        let ending = move.promotion.map { ", wird \($0 == .queen ? "zur" : "zum") \($0.germanName)" } ?? ""
        if let captured {
            text = "\(subject) schlägt \(captured.germanAccusative) auf \(move.to)\(ending)"
            short = "\(name) schlägt \(captured.germanAccusative)\(ending)"
        } else {
            text = "\(subject) nach \(move.to)\(ending)"
            short = "\(name) zieht\(ending)"
        }
    }

    /// Für Züge, die nicht gespielt wurden. `nil`, wenn der Zug in der Stellung nicht erlaubt ist.
    public init?(_ move: ChessMove, fen: String) {
        guard var game = ChessGame(fen: fen), let played = try? game.play(move) else { return nil }
        self.init(played)
    }

    /// Aktuelle Stellung der Partie, auch wenn sie durch Aufgabe beendet ist.
    public init?(_ move: ChessMove, in game: ChessGame) { self.init(move, fen: game.fen) }

    /// Die SAN nennt das Startfeld nur, wenn mehrere gleiche Figuren auf das Ziel können: `Nbd2` statt `Nd2`.
    private static func namesOrigin(_ san: String, _ kind: PieceKind) -> Bool {
        kind != .pawn && san.filter { !"x+#".contains($0) }.count > 3
    }
}
