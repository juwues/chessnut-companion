import ChessKit

public enum GameOutcome: Hashable, Sendable, Codable {
    /// `abandoned`: Der Gegner hat eine Online-Partie verlassen.
    /// `unknown`: nachgetragenes Ergebnis einer Partie, die ohne App gespielt wurde.
    public enum WinReason: String, Codable, Sendable { case checkmate, resignation, timeout, abandoned, unknown }
    public enum DrawReason: String, Codable, Sendable {
        case stalemate, repetition, fiftyMoves, insufficientMaterial, agreement, timeout
    }

    case win(Side, WinReason)
    case draw(DrawReason)

    /// Ergebnis in PGN-Schreibweise.
    public var pgnResult: String {
        switch self {
        case .win(.white, _): "1-0"
        case .win(.black, _): "0-1"
        case .draw: "1/2-1/2"
        }
    }

    public var winner: Side? {
        if case .win(let side, _) = self { side } else { nil }
    }
}

public struct PlayedMove: Hashable, Sendable {
    public let move: ChessMove
    public let san: String
    public let side: Side
    public let number: Int
    public let isCapture: Bool
    public let isCheck: Bool
    public let fenBefore: String
    public let fenAfter: String
}

public enum ChessGameError: Error, Equatable, Sendable {
    case illegalMove(String)
    case gameOver
}

/// Eine Partie mit vollständigen Regeln. Wertsemantik: Kopieren ist erlaubt und billig genug für Varianten.
public struct ChessGame: Sendable {
    public static let standardFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    public let startFEN: String
    public private(set) var moves: [PlayedMove] = []
    private var boards: [Board]
    private let startState: Board.State
    private var declaredOutcome: GameOutcome?
    /// Ein Server entscheidet über das Ende. Aus der Stellung folgen dann nur Matt und Patt: Bei Lichess geht eine Partie
    /// nach dreimaliger Wiederholung oder 50 Zügen weiter, bis jemand Remis verlangt.
    public private(set) var isRefereed = false

    public init() { self.init(fen: Self.standardFEN)! }

    public init?(fen: String) {
        guard Placement(fen: fen) != nil, fen.split(separator: " ").count == 6, let position = Position(fen: fen) else { return nil }
        startFEN = fen
        boards = [Board(position: position)]
        startState = Self.initialState(fen: fen)
    }

    /// Spielt eine gespeicherte Zugfolge nach. Wirft beim ersten illegalen Zug.
    public init(startFEN: String = ChessGame.standardFEN, moves: [ChessMove], isRefereed: Bool = false) throws {
        guard let game = ChessGame(fen: startFEN) else { throw ChessGameError.illegalMove(startFEN) }
        self = game
        // Was schon gespielt ist, ging offenbar weiter, auch nach einer Stellung, die remis hätte sein können.
        self.isRefereed = true
        for move in moves { try play(move) }
        self.isRefereed = isRefereed
    }

    /// Spielt eine Partie nach, die ein Server geleitet hat, Züge in englischer Kurzschreibweise.
    public init(refereed moves: [String]) throws {
        self.init()
        isRefereed = true
        for san in moves {
            guard let move = move(san: san) else { throw ChessGameError.illegalMove(san) }
            try play(move)
        }
    }

    /// ChessKit bewertet beim Laden einer Stellung die falsche Seite (die gerade nicht am Zug ist).
    /// Mit vertauschtem Zugrecht liefert es genau den Zustand, den wir brauchen.
    private static func initialState(fen: String) -> Board.State {
        var fields = fen.split(separator: " ").map(String.init)
        fields[1] = fields[1] == "w" ? "b" : "w"
        fields[3] = "-"
        guard let flipped = Position(fen: fields.joined(separator: " ")) else { return .active }
        return Board(position: flipped).state
    }

    private var state: Board.State { boards.count == 1 ? startState : board.state }
    private var board: Board { boards[boards.count - 1] }

    public var fen: String { board.position.fen }
    public var placement: Placement { Placement(fen: fen)! }
    public var sideToMove: Side { board.position.sideToMove == .white ? .white : .black }
    public var uciMoves: [String] { moves.map(\.move.uci) }
    public var lastMove: PlayedMove? { moves.last }
    public var isOver: Bool { outcome != nil }

    /// Stellung nach `ply` Halbzügen; 0 ist die Ausgangsstellung.
    public func fen(atPly ply: Int) -> String { boards[min(max(ply, 0), boards.count - 1)].position.fen }

    public var legalMoves: [ChessMove] {
        guard !isOver else { return [] }
        return board.position.pieces
            .filter { $0.color == board.position.sideToMove }
            .flatMap { legalMoves(from: Square($0.square.notation)!) }
    }

    public func legalMoves(from square: Square) -> [ChessMove] {
        guard !isOver, let piece = placement[square], piece.side == sideToMove else { return [] }
        return board.legalMoves(forPieceAt: square.kit).flatMap { target -> [ChessMove] in
            let to = Square(target.notation)!
            if piece.kind == .pawn, to.rank == 0 || to.rank == 7 {
                return PieceKind.promotions.map { ChessMove(from: square, to: to, promotion: $0) }
            }
            return [ChessMove(from: square, to: to)]
        }
    }

    public func isLegal(_ move: ChessMove) -> Bool { legalMoves(from: move.from).contains(move) }

    @discardableResult
    public mutating func play(_ move: ChessMove) throws -> PlayedMove {
        guard !isOver else { throw ChessGameError.gameOver }
        guard isLegal(move) else { throw ChessGameError.illegalMove(move.uci) }
        let before = fen
        let side = sideToMove
        var next = board
        guard var kitMove = next.move(pieceAt: move.from.kit, to: move.to.kit) else {
            throw ChessGameError.illegalMove(move.uci)
        }
        if let promotion = move.promotion {
            kitMove = next.completePromotion(of: kitMove, to: promotion.kit)
        }
        boards.append(next)
        let isCapture = if case .capture = kitMove.result { true } else { false }
        let played = PlayedMove(
            move: move,
            san: kitMove.san,
            side: side,
            number: Int(before.split(separator: " ")[5]) ?? 1,
            isCapture: isCapture,
            isCheck: kitMove.checkState == .check || kitMove.checkState == .checkmate,
            fenBefore: before,
            fenAfter: fen
        )
        moves.append(played)
        return played
    }

    /// Nimmt die letzten `count` Halbzüge zurück, auch nach Partieende.
    public mutating func undo(_ count: Int = 1) {
        let count = min(count, moves.count)
        guard count > 0 else { return }
        moves.removeLast(count)
        boards.removeLast(count)
        declaredOutcome = nil
    }

    public mutating func resign(_ side: Side) {
        guard !isOver else { return }
        declaredOutcome = .win(side.opposite, .resignation)
    }

    /// Zeit abgelaufen. Hat die andere Seite nur noch den König, kann sie nicht gewinnen: remis.
    /// Seltenere Stellungen ohne mögliches Matt zählen als Niederlage.
    public mutating func loseOnTime(_ side: Side) {
        guard !isOver else { return }
        let canWin = placement.pieces.contains { $0.piece.side == side.opposite && $0.piece.kind != .king }
        declaredOutcome = canWin ? .win(side.opposite, .timeout) : .draw(.timeout)
    }

    public mutating func agreeDraw() {
        guard !isOver else { return }
        declaredOutcome = .draw(.agreement)
    }

    /// Setzt ein gespeichertes Ergebnis, das nicht aus der Stellung folgt.
    public mutating func restore(outcome: GameOutcome?) {
        if positionOutcome == nil { declaredOutcome = outcome }
    }

    /// Übernimmt das Ergebnis des Servers, auch wenn die Stellung etwas anderes nahelegt. `nil`: Die Partie läuft.
    public mutating func settle(_ outcome: GameOutcome?) { declaredOutcome = outcome }

    public var outcome: GameOutcome? { declaredOutcome ?? positionOutcome }

    /// Warum die Stellung remis ist oder sein könnte, wenn es jemand verlangt.
    public var drawReason: GameOutcome.DrawReason? {
        if case .draw(let reason) = reachedOutcome { reason } else { nil }
    }

    private var positionOutcome: GameOutcome? {
        guard isRefereed else { return reachedOutcome }
        return switch reachedOutcome {
        case .win, .draw(.stalemate): reachedOutcome
        default: nil
        }
    }

    private var reachedOutcome: GameOutcome? {
        switch state {
        case .checkmate(let color): .win(color == .white ? .black : .white, .checkmate)
        case .draw(.stalemate): .draw(.stalemate)
        case .draw(.repetition): .draw(.repetition)
        case .draw(.fiftyMoves): .draw(.fiftyMoves)
        case .draw(.insufficientMaterial): .draw(.insufficientMaterial)
        default: nil
        }
    }

    /// Feld des Königs, der gerade im Schach steht.
    public var checkedKing: Square? {
        let color: ChessKit.Piece.Color
        switch state {
        case .check(let checked), .checkmate(let checked): color = checked
        default: return nil
        }
        return board.position.pieces.first { $0.kind == .king && $0.color == color }.map { Square($0.square.notation)! }
    }

    /// Übersetzt eine Engine-Variante in SAN. Bricht beim ersten illegalen Zug ab.
    public func san(forLine uci: [String]) -> [String] {
        var copy = self
        copy.declaredOutcome = nil
        var result: [String] = []
        for text in uci {
            guard let move = ChessMove(uci: text), let played = try? copy.play(move) else { break }
            result.append(played.san)
        }
        return result
    }

    /// Findet den legalen Zug zu einer englischen SAN-Angabe wie `Nf3`.
    public func move(san: String) -> ChessMove? {
        func plain(_ text: String) -> String { text.filter { !"+#!?".contains($0) } }
        let wanted = plain(san)
        // Jede Kurzschreibweise zu berechnen ist teuer. Meist bleiben nach dem Zielfeld nur ein oder zwei Züge übrig.
        let target = Square(String(wanted.prefix { $0 != "=" }.suffix(2)))
        return legalMoves.first { (target == nil || $0.to == target) && self.san(forLine: [$0.uci]).first.map(plain) == wanted }
    }
}

private extension Square {
    var kit: ChessKit.Square { ChessKit.Square(name) }
}

private extension PieceKind {
    var kit: ChessKit.Piece.Kind {
        switch self {
        case .pawn: .pawn
        case .knight: .knight
        case .bishop: .bishop
        case .rook: .rook
        case .queen: .queen
        case .king: .king
        }
    }
}
