import ChessDomain
import EngineKit

/// Aus wessen Mund ein Satz gemeint ist: Zieht der Spieler, heißt es „dein Turm“, zieht der Gegner, „sein Turm“.
struct Voice {
    let isPlayer: Bool

    /// Figur der ziehenden Seite.
    func own(_ kind: PieceKind, _ grammar: German.Case) -> String { German.own(isPlayer ? "dein" : "sein", kind, grammar) }
    /// Figur der Gegenseite.
    func other(_ kind: PieceKind, _ grammar: German.Case) -> String {
        isPlayer ? German.the(kind, grammar) : German.own("dein", kind, grammar)
    }
}

/// Wozu ein Zug gut ist, in einem Satz. Reihenfolge: das Wichtigste zuerst.
enum Purpose {
    enum Kind: Equatable {
        case mate(in: Int), tactic(Motif), recapture, escapesCheck, castles
        case rescues(PieceKind), guards(PieceKind)
        case check, develops(PieceKind), attacks(PieceKind), openFile, center
        case trade(PieceKind), freePawn, pawnTension
    }

    static func find(_ line: [ChessMove], score: Score, in game: ChessGame) -> Kind? {
        guard let move = line.first, let piece = game.placement[move.from] else { return nil }
        var next = game
        guard let played = try? next.play(move) else { return nil }
        let before = game.placement, after = next.placement, side = piece.side
        switch Motif.find(line, score: score, in: game) {
        case .mate(let count): return .mate(in: count)
        case let motif?: return .tactic(motif)
        case nil: break
        }
        if game.checkedKing != nil { return .escapesCheck }
        if piece.kind == .king, abs(move.from.file - move.to.file) == 2 { return .castles }
        let endangered = Attacks.endangered(side, in: before), still = Set(Attacks.endangered(side, in: after))
        if let square = endangered.first, let kind = before[square]?.kind {
            if square == move.from, !still.contains(move.to) { return .rescues(kind) }
            if square != move.from, after[square] == before[square], !still.contains(square) { return .guards(kind) }
        }
        if played.isCheck { return .check }
        if played.isCapture {
            let victim = before[move.to]?.kind ?? .pawn
            if victim != .pawn { return .trade(victim) }
            if Attacks.attackers(of: move.to, by: side.opposite, in: after).isEmpty { return .freePawn }
            if piece.kind == .pawn { return .pawnTension }
        }
        let home = side == .white ? 0 : 7
        if piece.kind == .knight || piece.kind == .bishop, move.from.rank == home, played.number <= 15 { return .develops(piece.kind) }
        let isSafe = !still.contains(move.to)
        let attacked = Attacks.targets(from: move.to, in: after).filter { square in
            guard let target = after[square], target.kind != .pawn, target.kind != .king else { return false }
            return Motif.value(target.kind) > Motif.value(piece.kind)
                || Attacks.attackers(of: square, by: side.opposite, in: after).isEmpty
        }.compactMap { after[$0]?.kind }.max { Motif.value($0) < Motif.value($1) }
        if isSafe, let attacked { return .attacks(attacked) }
        if piece.kind == .rook, move.from.file != move.to.file,
           !after.pieces.contains(where: { $0.piece.kind == .pawn && $0.square.file == move.to.file }) { return .openFile }
        if piece.kind == .pawn, played.number <= 10, (3...4).contains(move.to.file), (3...4).contains(move.to.rank) { return .center }
        return nil
    }

    /// Ganzer Satz mit „Das …“, bezogen auf den Zug davor.
    /// `isHypothetical`: Der Zug wurde nicht gespielt, also Konjunktiv.
    static func sentence(_ kind: Kind, _ voice: Voice, isHypothetical: Bool = false) -> String {
        if isHypothetical { return hypothetical(kind, voice) }
        return switch kind {
        case .mate(1): "Das ist matt."
        case .mate(let count): "Das führt in \(count) Zügen zum Matt."
        case .tactic(.wins(let victim, _, _)): "Das gewinnt \(voice.other(victim, .accusative))."
        case .tactic(.fork(_, _, let victim)): "Das greift zwei Ziele zugleich an und gewinnt \(voice.other(victim, .accusative))."
        case .tactic(.promotes): "Damit kommt \(voice.own(.pawn, .nominative)) zur Umwandlung."
        case .tactic(.mate): "Das führt zum Matt."
        case .recapture: "Das holt die Figur zurück."
        case .escapesCheck: "Das wehrt das Schach am besten ab."
        case .castles: "Das bringt \(voice.own(.king, .accusative)) in Sicherheit und den Turm ins Spiel."
        case .rescues(let kind): "Das bringt \(voice.own(kind, .accusative)) aus der Gefahr."
        case .guards(let kind): "Das schützt \(voice.own(kind, .accusative))."
        case .check: "Das gibt Schach."
        case .develops: "Das bringt eine neue Figur ins Spiel."
        case .attacks(let kind): "Das greift \(voice.other(kind, .accusative)) an."
        case .openFile: "Der Turm bekommt dort eine offene Linie."
        case .trade(let kind): "Das tauscht \(voice.other(kind, .accusative)) ab."
        case .freePawn: "Das holt einen Bauern."
        case .pawnTension: "Das löst die Spannung zwischen den Bauern auf."
        case .center: "Das nimmt Raum im Zentrum."
        }
    }

    private static func hypothetical(_ kind: Kind, _ voice: Voice) -> String {
        switch kind {
        case .mate(1): "Das wäre matt."
        case .mate(let count): "Das würde in \(count) Zügen zum Matt führen."
        case .tactic(.wins(let victim, _, _)): "Das würde \(voice.other(victim, .accusative)) gewinnen."
        case .tactic(.fork(_, _, let victim)): "Das würde zwei Ziele zugleich angreifen und \(voice.other(victim, .accusative)) gewinnen."
        case .tactic(.promotes): "Damit käme \(voice.own(.pawn, .nominative)) zur Umwandlung."
        case .tactic(.mate): "Das würde zum Matt führen."
        case .recapture: "Das würde die Figur zurückholen."
        case .escapesCheck: "Das würde das Schach am besten abwehren."
        case .castles: "Das würde \(voice.own(.king, .accusative)) in Sicherheit und den Turm ins Spiel bringen."
        case .rescues(let kind): "Das würde \(voice.own(kind, .accusative)) aus der Gefahr bringen."
        case .guards(let kind): "Das würde \(voice.own(kind, .accusative)) schützen."
        case .check: "Das gäbe Schach."
        case .develops: "Das würde eine neue Figur ins Spiel bringen."
        case .attacks(let kind): "Das würde \(voice.other(kind, .accusative)) angreifen."
        case .openFile: "Der Turm bekäme dort eine offene Linie."
        case .trade(let kind): "Das würde \(voice.other(kind, .accusative)) abtauschen."
        case .freePawn: "Das würde einen Bauern gewinnen."
        case .pawnTension: "Das würde die Spannung zwischen den Bauern auflösen."
        case .center: "Das würde Raum im Zentrum gewinnen."
        }
    }

    /// Eindeutig genug, dass ein LLM nichts Wesentliches hinzufügen würde.
    static func isConcrete(_ kind: Kind?) -> Bool {
        switch kind {
        case .mate, .tactic, .recapture, .castles, .rescues, .guards, .develops: true
        case .escapesCheck, .check, .attacks, .openFile, .center, .trade, .freePawn, .pawnTension, nil: false
        }
    }
}
