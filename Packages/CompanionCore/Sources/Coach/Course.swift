import ChessDomain
import EngineKit

/// Eine Variante Zug für Zug, so wie man sie am Brett nachspielen würde. Grundlage für Sätze, die den Weg nennen statt nur das Ergebnis.
struct Course {
    struct Step {
        let move: ChessMove
        let side: Side
        let piece: PieceKind
        let victim: PieceKind?
        let isCheck: Bool
        let isMate: Bool
        let before: ChessGame
        let after: ChessGame
        /// Materialstand danach, aus Sicht von `Course.side`.
        let balance: Int
        /// Als Nächstes schlägt niemand, höchstens woanders einen Bauern. Der Stand ist also kein halber Abtausch.
        var isQuiet = true
    }

    /// Für wen gerechnet wird. Nicht unbedingt die Seite, die beginnt.
    let side: Side
    private(set) var steps: [Step] = []

    /// Weiter vorauszudenken hilft in einer Erklärung niemandem.
    static let horizon = 11

    init(_ line: [ChessMove], in game: ChessGame, for side: Side) {
        self.side = side
        guard var position = ChessGame(fen: game.fen) else { return }
        for move in line.prefix(Self.horizon) {
            let before = position
            guard let piece = before.placement[move.from]?.kind, let played = try? position.play(move) else { break }
            if !steps.isEmpty { steps[steps.count - 1].isQuiet = !played.isCapture || move.to != steps[steps.count - 1].move.to && (before.placement[move.to]?.kind ?? .pawn) == .pawn }
            steps.append(Step(move: move, side: played.side, piece: piece,
                              victim: played.isCapture ? before.placement[move.to]?.kind ?? .pawn : nil,
                              isCheck: played.isCheck, isMate: position.outcome?.winner == played.side,
                              before: before, after: position, balance: Motif.balance(side, position.placement)))
        }
        if let last = steps.last, last.victim != nil {
            steps[steps.count - 1].isQuiet = !position.legalMoves.contains { $0.to == last.move.to }
        }
    }

    /// Der früheste eigene Schlagzug, nach dem der Gewinn feststeht: Der Stand bleibt über `baseline`, und viel mehr kommt nicht nach.
    func settled(above baseline: Int, from start: Int = 0) -> Int? {
        let final = finalBalance ?? baseline
        return steps.indices.dropFirst(start).first { index in
            (index > 0 || Self.exchange(steps[index]) > 0) && steps[index].side == side && steps[index].victim != nil && steps[index].isQuiet
                && steps[index].balance > baseline && steps[index].balance >= final - 1
                && steps[(index + 1)...].allSatisfy { !$0.isQuiet || $0.balance > baseline }
        }
    }

    /// Was ein Schlagzug einbringt, wenn danach alle auf diesem Feld weiterschlagen, solange es sich lohnt. Den ersten Zug einer Variante
    /// beurteilt der Leser so: Lässt der Gegner das Zurückschlagen darin aus, ist die Beute trotzdem nicht gewonnen.
    static func exchange(_ step: Step) -> Int {
        guard let victim = step.victim else { return 0 }
        func retake(_ game: ChessGame, _ standing: PieceKind) -> Int {
            func price(_ move: ChessMove) -> Int { game.placement[move.from].map { $0.kind == .king ? 100 : Motif.value($0.kind) } ?? 100 }
            guard let move = game.legalMoves.filter({ $0.to == step.move.to }).min(by: { (price($0), $0.uci) < (price($1), $1.uci) }),
                  let piece = game.placement[move.from]?.kind else { return 0 }
            var next = game
            guard (try? next.play(move)) != nil else { return 0 }
            return max(0, Motif.value(standing) - retake(next, piece))
        }
        return Motif.value(victim) - retake(step.after, step.move.promotion ?? step.piece)
    }

    /// Ob sich das Zurückschlagen für die Gegenseite lohnt.
    static func isRetaken(_ step: Step) -> Bool { step.victim.map { exchange(step) < Motif.value($0) } ?? false }

    /// Materialstand am letzten ruhigen Punkt.
    var finalBalance: Int? { steps.last { $0.isQuiet }?.balance }

    /// Der wertvollste Schlagzug bis `end`, der nicht bloß Teil eines Tauschs war.
    func prize(upTo end: Int, from start: Int = 0) -> (index: Int, step: Step)? {
        let trade = trade(upTo: end)
        return steps.indices.filter { index in
            guard index >= start, index <= end, steps[index].side == side, let victim = steps[index].victim else { return false }
            return trade?.gained(victim) ?? true
        }
        .max { Motif.value(steps[$0].victim ?? .pawn) < Motif.value(steps[$1].victim ?? .pawn) }
        .map { ($0, steps[$0]) }
    }

    /// Der Schlagzug, der sich in absehbarer Zeit auszahlt.
    func gain(above baseline: Int) -> (index: Int, step: Step)? {
        settled(above: baseline).flatMap { $0 <= 6 ? prize(upTo: $0) : nil }
    }

    /// Wo die Figur, die in diesem Schritt geschlagen wird, am Anfang stand.
    func origin(of index: Int) -> Square? {
        guard steps.indices.contains(index), let victim = steps[index].victim else { return nil }
        let square = steps[..<index].reversed().reduce(steps[index].move.to) { $1.side != steps[index].side && $1.move.to == $0 ? $1.move.from : $0 }
        return steps[0].before.placement[square] == Piece(steps[index].side.opposite, victim) ? square : nil
    }

    /// Ob die Figur, die am Anfang auf diesem Feld steht, die Variante übersteht.
    func keeps(_ square: Square) -> Bool { steps.first?.before.placement[square] != nil && fall(of: square) == nil }

    /// Der Schritt, in dem die Figur geschlagen wird, die am Anfang auf diesem Feld steht.
    func fall(of square: Square) -> Int? {
        guard let piece = steps.first?.before.placement[square] else { return nil }
        var current = square
        return steps.firstIndex { step in
            if step.move.from == current { current = step.move.to }
            return step.after.placement[current]?.side != piece.side
        }
    }

    /// Was beide Seiten bis einschließlich `end` geschlagen haben, gleiche Figuren gegeneinander aufgerechnet.
    /// `nil` nach einer Umwandlung: Dann stimmt die Rechnung mit Figurennamen nicht mehr.
    func trade(upTo end: Int) -> Trade? {
        guard steps.indices.contains(end), !steps[...end].contains(where: { $0.move.promotion != nil }) else { return nil }
        var trade = Trade()
        for step in steps[...end] {
            guard let victim = step.victim else { continue }
            if step.side == side { trade.gain(victim) } else { trade.lose(victim) }
        }
        return trade
    }
}

/// Bilanz eines Abtauschs.
struct Trade: Equatable {
    private(set) var won: [PieceKind: Int] = [:]
    private(set) var lost: [PieceKind: Int] = [:]

    mutating func gain(_ kind: PieceKind) { if lost[kind, default: 0] > 0 { lost[kind, default: 0] -= 1 } else { won[kind, default: 0] += 1 } }
    mutating func lose(_ kind: PieceKind) { if won[kind, default: 0] > 0 { won[kind, default: 0] -= 1 } else { lost[kind, default: 0] += 1 } }

    func gained(_ kind: PieceKind) -> Bool { won[kind, default: 0] > 0 }

    /// Genau diese eine Figur und sonst nichts.
    func isOnly(_ kind: PieceKind) -> Bool { won.filter { $0.value > 0 } == [kind: 1] && !lost.contains { $0.value > 0 } }

    var value: Int { Self.value(won) - Self.value(lost) }
    /// „die Dame und zwei Bauern“, `nil`, wenn nichts übrig bleibt. `queen`: Dame gibt es nur eine, da klingt „eine“ falsch.
    func wonText(queen: String = "die Dame") -> String? { Self.text(won, queen) }
    func lostText(queen: String = "deine Dame") -> String? { Self.text(lost, queen) }

    private static func value(_ pieces: [PieceKind: Int]) -> Int { pieces.reduce(0) { $0 + Motif.value($1.key) * $1.value } }

    private static func text(_ pieces: [PieceKind: Int], _ queen: String) -> String? {
        let parts = [PieceKind.queen, .rook, .bishop, .knight, .pawn].compactMap { kind -> String? in
            let count = pieces[kind, default: 0]
            return count == 0 ? nil : count == 1 && kind == .queen ? queen : German.some(count, kind)
        }
        return parts.isEmpty ? nil : German.list(parts)
    }
}

/// Ein Zug der Variante als Satzteil, aus Sicht des Lesers: Er zieht („schlägst du“) oder sein Gegner („schlägt dein Gegner“).
struct StepPhrase {
    private let isMine: Bool
    /// „mit dem Turm“, „mit deinem Turm von e8“
    private let tool: String
    /// Womit der Satz weitergeht. Infinitiv und gebeugte Form unterscheiden sich nur in Verb und Stellung.
    private let core: (object: String, verb: Verb)
    private let extra: (object: String, verb: Verb)?

    private enum Verb {
        case take, give, move, attack, mate, get, castle
        var infinitive: String {
            switch self { case .take: "schlagen"; case .give: "geben"; case .move: "ziehen"; case .attack: "angreifen"; case .mate: "matt setzen"; case .get: "holen"; case .castle: "rochieren" }
        }
        func finite(_ isMine: Bool) -> String {
            switch self {
            case .take: isMine ? "schlägst" : "schlägt"
            case .give: isMine ? "gibst" : "gibt"
            case .move: isMine ? "ziehst" : "zieht"
            case .attack: isMine ? "greifst" : "greift"
            case .mate: "setzt"
            case .get: isMine ? "holst" : "holt"
            case .castle: isMine ? "rochierst" : "rochiert"
            }
        }
        var particle: String { switch self { case .attack: " an"; case .mate: " matt"; default: "" } }
    }

    init?(_ step: Course.Step, reader: Side) {
        guard let wording = MoveWording(step.move, in: step.before) else { return nil }
        isMine = step.side == reader
        let own = isMine ? "dein" : "sein", kind = step.piece, target = step.move.to
        let origin = wording.namesOrigin ? " von \(step.move.from)" : ""
        // „mit dem Turm den Turm schlagen“ ließe offen, welcher welcher ist.
        tool = "mit " + (step.victim == kind && isMine ? German.own(own, kind, .dative) : German.the(kind, .dative)) + origin
        let board = step.after.placement
        let targets = Self.targets(of: step)
        let isDirectCheck = step.isCheck && Attacks.targets(from: target, in: board).contains { board[$0]?.kind == .king }
        let isMine = isMine
        func other(_ kind: PieceKind) -> String { isMine ? German.the(kind, .accusative) : German.own("dein", kind, .accusative) }
        let named = German.list(targets.map { "\(other($0.kind)) auf \($0.square)" })

        if step.isMate { core = ("\(tool) auf \(target)", .mate); extra = nil; return }
        if let victim = step.victim {
            core = ("\(tool) \(other(victim)) auf \(target)", .take)
        } else if let promotion = step.move.promotion {
            core = ("\(isMine ? "dir" : "sich") \(tool) auf \(target) \(German.own("ein", promotion, .accusative))", .get)
        } else if kind == .king, abs(step.move.from.file - target.file) == 2 {
            core = ("", .castle)
        } else if isDirectCheck {
            core = ("\(tool) auf \(target) Schach", .give)
            extra = named.isEmpty ? nil : ("zugleich \(named)", .attack)
            return
        } else {
            core = ("\(German.the(kind, .accusative))\(origin) nach \(target)", .move)
        }
        extra = step.isCheck ? ("dabei Schach", .give) : named.isEmpty ? nil : ("damit \(named)", .attack)
    }

    /// „mit dem Turm auf g8 Schach geben“, für Sätze mit „kann“
    var infinitive: String {
        [core, extra].compactMap { $0 }.map { ($0.object.isEmpty ? "" : $0.object + " ") + $0.verb.infinitive }.joined(separator: " und ")
    }

    /// „schlägst du mit der Dame den Läufer auf e6“, nach „Dann …“ oder einem Nebensatz. `again`: Der Gegner war im Satz davor schon genannt.
    /// `isLast`: Der Satz endet hier, neue Angriffe danach spielen keine Rolle mehr. `isPlain`: nur der Zug, auch ohne Schach.
    func clause(again: Bool = false, adverb: String = "", isLast: Bool = false, isPlain: Bool = false) -> String {
        let subject = isMine ? "du" : again ? "er" : "dein Gegner"
        let first = [core.verb.finite(isMine), subject, adverb, core.object].filter { !$0.isEmpty }.joined(separator: " ") + core.verb.particle
        return first + ((isPlain || isLast && extra?.verb == .attack ? nil : extra).map { " und \($0.verb.finite(isMine)) \($0.object)\($0.verb.particle)" } ?? "")
    }

    /// Figuren, die der Zug neu angreift und die dadurch wirklich in Gefahr sind. Ohne König und Bauern.
    static func targets(of step: Course.Step) -> [(kind: PieceKind, square: Square)] {
        let board = step.after.placement, before = step.before.placement, target = step.move.to
        // Wer selbst geschlagen werden kann, droht nichts.
        guard !step.after.legalMoves.contains(where: { $0.to == target }) || !Attacks.attackers(of: target, by: step.side, in: board).isEmpty
                && !Attacks.endangered(step.side, in: board).contains(target) else { return [] }
        let known = Set(Attacks.targets(from: step.move.from, in: before))
        return Attacks.targets(from: target, in: board).compactMap { square in
            guard let piece = board[square], piece.kind != .king, piece.kind != .pawn, !known.contains(square),
                  Motif.value(piece.kind) > Motif.value(step.piece) || Attacks.attackers(of: square, by: step.side.opposite, in: board).isEmpty
            else { return nil }
            return (piece.kind, square)
        }
        .sorted { Motif.value($0.kind) > Motif.value($1.kind) }
    }
}
