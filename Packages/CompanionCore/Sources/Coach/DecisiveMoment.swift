import Analysis
import ChessDomain

/// Woran man eine Partie in der Liste wiedererkennt. Hier steht kein Brett daneben, deshalb zählt nur,
/// was wirklich geschah: Eine Figur ist erst verloren, wenn sie geschlagen wurde.
public struct DecisiveMoment: Hashable, Sendable {
    public enum Event: Hashable, Sendable { case losesPiece(PieceKind), allowsMate, missesMate, missesPiece(PieceKind), turningPoint }

    /// Wessen Fehler es war.
    public var side: Side
    public var event: Event
    /// Halbzug, mit dem es geschah: der Fehler selbst oder der Zug, der die Figur schlug. Die Stellung danach zeigt den Moment.
    public var ply: Int
    /// Zugnummer, wie sie in der Partie steht.
    public var number: Int

    public init(side: Side, event: Event, ply: Int, number: Int) { self.side = side; self.event = event; self.ply = ply; self.number = number }

    fileprivate init(side: Side, event: Event, ply: Int, in game: ChessGame) {
        self.init(side: side, event: event, ply: ply, number: game.moves[ply].number)
    }

    /// Aus Sicht eines Spielers: „Dame verloren in Zug 12“
    public func text(for player: Side) -> String {
        if event == .allowsMate, side != player { return "Mattangriff ab Zug \(number)" }
        let what = switch (event, side == player) {
        case (.losesPiece(let kind), true): "\(kind.germanName) verloren"
        case (.losesPiece(let kind), false): "\(kind.germanName) gewonnen"
        case (.allowsMate, _): "Matt zugelassen"
        case (.missesMate, true): "Matt verpasst"
        case (.missesMate, false): "Matt entgangen"
        case (.missesPiece(let kind), true): "\(kind.germanName) nicht gewonnen"
        case (.missesPiece, false), (.turningPoint, _): "Wendepunkt"
        }
        return "\(what) in Zug \(number)"
    }

    /// Zu zweit, `name` ist die Seite mit dem Fehler: „Schwarz verliert in Zug 12 die Dame“
    public func text(naming name: String) -> String {
        switch event {
        case .losesPiece(let kind): "\(name) verliert in Zug \(number) \(German.the(kind, .accusative))"
        case .allowsMate: "\(name) lässt in Zug \(number) ein Matt zu"
        case .missesMate: "\(name) verpasst in Zug \(number) ein Matt"
        case .missesPiece(let kind): "\(name) verpasst in Zug \(number) \(German.the(kind, .accusative))"
        case .turningPoint: "Wendepunkt in Zug \(number)"
        }
    }
}

extension LocalCoach {
    /// Ab hier hatte die unterlegene Seite kein Gleichgewicht mehr.
    private static let lostBelow = 40.0
    /// So weit nach dem Fehler darf die Figur fallen, in Halbzügen.
    private static let reach = 6

    /// `nil`, wenn die Partie nicht an einem einzelnen Zug hing.
    public static func decisiveMoment(of game: ChessGame, review: GameReview) -> DecisiveMoment? {
        let errors = decisiveErrors(review, game.outcome).filter { game.moves.indices.contains($0.ply) }
        guard let first = errors.first else { return nil }
        // An eine verlorene Figur erinnert man sich eher als an den Zug, der sie einleitete.
        let visible = errors.lazy.compactMap { visibleLoss(after: $0, in: game) }.first
        if let visible { return visible }
        let event: DecisiveMoment.Event = switch slip(first.ply, review, game)?.lapse {
        case .missesMate: .missesMate
        case .missesPiece(let kind): .missesPiece(kind)
        default: .turningPoint
        }
        if event == .turningPoint, review.verdict(for: first.side, in: game).story.rulesOutTurningPoint { return nil }
        return DecisiveMoment(side: first.side, event: event, ply: first.ply, in: game)
    }

    /// Der Fehler, nach dem der Verlierer nie mehr zurückkam, und seine weiteren. Ohne Verlierer der größte der Partie.
    private static func decisiveErrors(_ review: GameReview, _ outcome: GameOutcome?) -> [ReviewedMove] {
        let end = review.winChances(for: .white).last ?? 50
        let loser: Side? = if let outcome { outcome.winner?.opposite } else { end < lostBelow ? .white : 100 - end < lostBelow ? .black : nil }
        guard let loser else {
            let biggest = Side.allCases.flatMap(review.errors(of:)).max { ($0.winLoss, $1.ply) < ($1.winLoss, $0.ply) }
            return biggest.map { [$0] } ?? []
        }
        let chances = review.winChances(for: loser)
        // Zeit oder Aufgabe in spielbarer Stellung: Kein Zug hat die Partie entschieden.
        guard let last = chances.lastIndex(where: { $0 >= lostBelow }), last < chances.count - 1 else { return [] }
        return review.errors(of: loser).filter { $0.ply >= last }
    }

    /// Was nach dem Fehler wirklich auf dem Brett geschah: Matt oder eine Figur, die ohne Gegenwert fiel.
    private static func visibleLoss(after error: ReviewedMove, in game: ChessGame) -> DecisiveMoment? {
        let ply = error.ply, side = error.side
        if game.outcome == .win(side.opposite, .checkmate), case .mate = error.scoreAfter, game.moves.count - ply <= 2 * Motif.longestMate + 1 {
            return DecisiveMoment(side: side, event: .allowsMate, ply: ply, in: game)
        }
        let end = min(ply + reach + 1, game.moves.count)
        // Ein Schlagzug direkt davor gehört zum Tausch.
        let start = ply > 0 && game.moves[ply - 1].isCapture ? ply - 1 : ply
        func balance(_ ply: Int) -> Int { Placement(fen: game.fen(atPly: ply)).map { Motif.balance(side, $0) } ?? 0 }
        // Kurz vor und nach dem Ende auch, sonst zählte ein halber Tausch als Verlust.
        guard (end - 1...end + 1).allSatisfy({ balance($0) <= balance(start) - 2 }) else { return nil }

        var lost: [(kind: PieceKind, ply: Int)] = [], won: [PieceKind] = []
        for index in start..<end where game.moves[index].isCapture {
            let move = game.moves[index], kind = Placement(fen: move.fenBefore)?[move.move.to]?.kind ?? .pawn
            if move.side == side { won.append(kind) } else { lost.append((kind, index)) }
        }
        // Dame gegen Dame ist kein Verlust der Dame.
        for kind in won { if let index = lost.firstIndex(where: { $0.kind == kind }) { lost.remove(at: index) } }
        guard let worst = lost.max(by: { Motif.value($0.kind) < Motif.value($1.kind) }), worst.kind != .pawn else { return nil }
        return DecisiveMoment(side: side, event: .losesPiece(worst.kind), ply: worst.ply, in: game)
    }
}
