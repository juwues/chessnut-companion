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

/// Wozu ein Zug gut ist. Nur Belegbares aus Stellung und Variante, das Wichtigste zuerst.
enum Purpose {
    enum Kind: Equatable {
        case mate(in: Int), tactic(Motif), recapture, escapesCheck, castles
        case rescues(PieceKind), guards(PieceKind)
        case check, develops(PieceKind), attacks(PieceKind, on: Square, by: PieceKind), openFile, center
        case trade(PieceKind), freePawn, pawnTension
        case freesPassedPawn, activatesKing, activates(PieceKind)
        // Nur im Vergleich mit einem anderen Zug:
        case preventsMate, keeps(PieceKind), keepsCastling
        /// Die Figur geht so oder so vom Brett, hier aber im Tausch.
        case trades(PieceKind, for: PieceKind)
        /// Was im nächsten eigenen Zug möglich gewesen wäre.
        case next(MoveOption)
    }

    struct MoveOption: Equatable {
        var move: ChessMove
        /// „mit dem Läufer den Bauern auf b7 schlagen“
        var text: String
    }

    static func find(_ line: [ChessMove], score: Score, in game: ChessGame) -> Kind? { all(line, score: score, in: game).first }

    static func all(_ line: [ChessMove], score: Score, in game: ChessGame) -> [Kind] {
        guard let move = line.first, let piece = game.placement[move.from] else { return [] }
        var next = game
        guard let played = try? next.play(move) else { return [] }
        let before = game.placement, after = next.placement, side = piece.side
        var found: [Kind] = []
        switch Motif.find(line, score: score, in: game) {
        case .mate(let count): found.append(.mate(in: count))
        case let motif?: found.append(.tactic(motif))
        case nil: break
        }
        if game.checkedKing != nil { found.append(.escapesCheck) }
        let isCastling = piece.kind == .king && abs(move.from.file - move.to.file) == 2
        if isCastling { found.append(.castles) }
        // Wer gleich wieder geschlagen wird, ist nicht gerettet und greift auch nichts an.
        let isTraded = line.dropFirst().first?.to == move.to || Course([move], in: game, for: side).steps.first.map(Course.isRetaken) ?? false
        let endangered = Attacks.endangered(side, in: before), still = Set(Attacks.endangered(side, in: after))
        if let square = endangered.first, let kind = before[square]?.kind {
            if square == move.from, !still.contains(move.to), !isTraded { found.append(.rescues(kind)) }
            if square != move.from, after[square] == before[square], !still.contains(square) { found.append(.guards(kind)) }
        }
        if played.isCheck { found.append(.check) }
        if played.isCapture {
            let victim = before[move.to]?.kind ?? .pawn
            if victim != .pawn {
                found.append(.trade(victim))
            } else if Attacks.attackers(of: move.to, by: side.opposite, in: after).isEmpty {
                found.append(.freePawn)
            } else if piece.kind == .pawn {
                found.append(.pawnTension)
            }
        }
        let home = side == .white ? 0 : 7
        if piece.kind == .knight || piece.kind == .bishop, move.from.rank == home, played.number <= 15 { found.append(.develops(piece.kind)) }
        let isSafe = !still.contains(move.to) && !isTraded
        let attacked = Attacks.targets(from: move.to, in: after).filter { square in
            guard let target = after[square], target.kind != .pawn, target.kind != .king else { return false }
            return Motif.value(target.kind) > Motif.value(piece.kind)
                || Attacks.attackers(of: square, by: side.opposite, in: after).isEmpty
        }.max { Motif.value(after[$0]?.kind ?? .pawn) < Motif.value(after[$1]?.kind ?? .pawn) }
        if isSafe, let attacked, let kind = after[attacked]?.kind { found.append(.attacks(kind, on: attacked, by: piece.kind)) }
        if piece.kind == .rook, !isTraded, move.from.file != move.to.file,
           !after.pieces.contains(where: { $0.piece.kind == .pawn && $0.square.file == move.to.file }) { found.append(.openFile) }
        if piece.kind == .pawn, !played.isCapture, played.number <= 10, (3...4).contains(move.to.file), (3...4).contains(move.to.rank) { found.append(.center) }
        if piece.kind == .pawn, !isTraded, isPassed(move.to, side, after) { found.append(.freesPassedPawn) }
        if piece.kind == .king, !isCastling, isEndgame(before), distanceToCenter(move.to) < distanceToCenter(move.from) { found.append(.activatesKing) }
        if isSafe, [.knight, .bishop, .rook, .queen].contains(piece.kind),
           Attacks.reach(from: move.to, in: after) >= Attacks.reach(from: move.from, in: before) + 4 { found.append(.activates(piece.kind)) }
        return found
    }

    /// Warum der beste Zug mehr gebracht hätte als der gespielte, höchstens zwei Gründe.
    /// Was der gespielte Zug auch leistet, erklärt den Unterschied nicht und fällt weg.
    static func advantages(_ facts: MoveFacts, _ voice: Voice) -> [Kind] {
        guard let best = facts.best.first, best != facts.move else { return [] }
        let same = achieved(by: facts)
        // Jeder erlaubte Zug beendet ein Schach, das ist nie ein Vorteil.
        var found = all(facts.best, score: facts.scoreBefore, in: facts.before).filter { kind in
            if kind == .escapesCheck { return false }
            // Ein Angriff mit dem Bauern wiegt mehr als einer mit dem Läufer, der sich abtauschen lässt.
            guard case .attacks(_, let square, let attacker) = kind else { return !same.contains(kind) }
            return !same.contains { if case .attacks(_, square, let other) = $0 { Motif.value(other) <= Motif.value(attacker) } else { false } }
        }
        switch found.first {
        case .mate(let count): return [.mate(in: count)]
        case .tactic(let motif):
            // Der Gewinn kommt erst später: Dann hilft es zu sagen, womit der Zug ihn einleitet.
            if case .wins(_, let square, false) = motif,
               let attack = found.first(where: { if case .attacks(_, square, _) = $0 { true } else { false } }) {
                return [attack, .tactic(motif)]
            }
            return [.tactic(motif)]
        default: break
        }

        var defence: [Kind] = []
        switch facts.loss {
        case .mate: defence = [.preventsMate]
        case .wins(let kind, _, _), .fork(_, _, let kind):
            if !found.contains(.rescues(kind)), !found.contains(.guards(kind)), let home = facts.home(ofLost: kind), let fate = fate(of: home, facts) {
                defence = [fate]
                if case .trades = fate { found.removeAll { if case .trade = $0 { true } else { false } } }
            }
        case .promotes, nil: break
        }
        found = defence + found
        if losesCastling(facts, facts.move), !losesCastling(facts, best), !found.contains(.castles) { found.append(.keepsCastling) }
        let strong = found.filter { isStrong($0) }
        var result = Array(strong.prefix(2))
        // „Angegriffen“ und „danach schlagen können“ wäre zweimal dasselbe.
        if result.count < 2, let option = followUp(facts, voice), !result.contains(where: { if case .attacks(_, option.move.to, _) = $0 { true } else { false } }) {
            result.append(.next(option))
        }
        result += found.filter { !isStrong($0) }.prefix(2 - result.count)
        return result
    }

    /// Was nach dem besten Zug aus der eigenen Figur wird, die der gespielte verliert. `nil`, wenn sich dazu nichts Klares sagen lässt.
    static func fate(of home: Square, _ facts: MoveFacts) -> Kind? {
        let course = Course(facts.best, in: facts.before, for: facts.side), steps = course.steps
        guard let first = steps.first, let kind = facts.before.placement[home]?.kind else { return nil }
        // Mehr als die eigene Figur wert, ist es ein Gewinn, und den nennt schon ein anderer Grund.
        func trade(_ prize: PieceKind?) -> Kind? { prize.flatMap { Motif.value($0) >= 3 && Motif.value($0) <= Motif.value(kind) ? .trades(kind, for: $0) : nil } }
        // Schlägt sie selbst und lässt sich zurückschlagen, ist es ein Tausch, auch wenn die Variante das auslässt.
        if first.move.from == home, Course.isRetaken(first) { return trade(first.victim) }
        // Ein Abtausch viele Züge später ändert nichts daran, dass sie jetzt bleibt.
        guard let end = course.fall(of: home), end < 5 else { return .keeps(kind) }
        let fall = steps[end], isRetaking = end > 0 && steps[end - 1].move.to == fall.move.to && steps[end - 1].victim != nil
        if isRetaking { return trade(steps[end - 1].victim) }
        return steps.indices.contains(end + 1) && steps[end + 1].move.to == fall.move.to ? trade(steps[end + 1].victim) : nil
    }

    /// Was der gespielte Zug auch schon leistet.
    static func achieved(by facts: MoveFacts) -> [Kind] {
        let found = all([facts.move] + facts.reply, score: facts.scoreAfter, in: facts.before)
        // Ob die Figur wegzieht oder Deckung bekommt: Außer Gefahr ist sie so oder so.
        return found + found.compactMap { kind in switch kind { case .rescues(let kind): .guards(kind); case .guards(let kind): .rescues(kind); default: nil } }
    }

    /// Schlagzug oder Rochade, die die beste Variante als Nächstes vorsieht, der gespielte Zug aber nicht mehr.
    private static func followUp(_ facts: MoveFacts, _ voice: Voice) -> MoveOption? {
        guard facts.best.count >= 3 else { return nil }
        let move = facts.best[2]
        guard !(facts.reply.count >= 2 && facts.reply[1] == move) else { return nil }
        var game = facts.before
        guard (try? game.play(facts.best[0])) != nil else { return nil }
        let waiting = game
        guard let reply = try? game.play(facts.best[1]) else { return nil }
        // Zurückschlagen ist kein neuer Gewinn.
        guard !(reply.isCapture && reply.move.to == move.to), let piece = game.placement[move.from] else { return nil }
        let isCastling = piece.kind == .king && abs(move.from.file - move.to.file) == 2
        // Macht erst die Antwort des Gegners den Zug möglich, gehört sie als Bedingung dazu, sonst ist der Satz falsch.
        guard allows(move, taking: game.placement[move.to]?.kind, in: waiting) else { return nil }
        if !isCastling {
            guard let victim = game.placement[move.to],
                  Motif.value(victim.kind) > Motif.value(piece.kind) || Attacks.attackers(of: move.to, by: facts.side.opposite, in: game.placement).isEmpty
            else { return nil }
        }
        guard let phrase = MovePhrase(move, in: game, voice) else { return nil }
        return MoveOption(move: move, text: phrase.infinitive)
    }

    /// Ob der Zug mit derselben Beute auch ginge, wenn der Gegner gar nicht antwortete. `game`: der Gegner ist am Zug.
    static func allows(_ move: ChessMove, taking victim: PieceKind?, in game: ChessGame) -> Bool {
        game.placement[move.to]?.kind == victim && FactPack.flipped(game)?.isLegal(move) == true
    }

    static func losesCastling(_ facts: MoveFacts, _ move: ChessMove) -> Bool {
        var next = facts.before
        let isCastling = facts.before.placement[move.from]?.kind == .king && abs(move.from.file - move.to.file) == 2
        guard !isCastling, (try? next.play(move)) != nil else { return false }
        return canCastle(facts.before, facts.side) && !canCastle(next, facts.side)
    }

    private static func canCastle(_ game: ChessGame, _ side: Side) -> Bool {
        let fields = game.fen.split(separator: " ")
        return fields.count > 2 && fields[2].contains { "KQkq".contains($0) && $0.isUppercase == (side == .white) }
    }

    /// Gründe zweiter Wahl: richtig, erklären aber selten den ganzen Unterschied.
    static func isStrong(_ kind: Kind) -> Bool {
        switch kind {
        case .check, .pawnTension, .activates, .keepsCastling, .escapesCheck: false
        default: true
        }
    }

    /// Der andere Zug vermeidet nur, was der gespielte kostet.
    static func isSafety(_ kind: Kind) -> Bool {
        switch kind {
        case .preventsMate, .keeps, .trades, .rescues, .guards: true
        default: false
        }
    }

    private static func isPassed(_ square: Square, _ side: Side, _ board: Placement) -> Bool {
        (side == .white ? square.rank >= 4 : square.rank <= 3) && Attacks.isPassed(square, side, in: board)
    }

    private static func isEndgame(_ board: Placement) -> Bool {
        board.pieces.filter { $0.piece.kind != .king && $0.piece.kind != .pawn }.reduce(0) { $0 + Motif.value($1.piece.kind) } <= 13
    }

    private static func distanceToCenter(_ square: Square) -> Int {
        max(max(3 - square.file, square.file - 4), max(3 - square.rank, square.rank - 4))
    }

    // MARK: - Sätze

    /// Ganzer Satz mit „Das …“, für einen Zug, der noch bevorsteht.
    static func sentence(_ kind: Kind, _ voice: Voice) -> String {
        switch kind {
        case .mate(1): "Das ist matt."
        case .mate(let count): "Das führt in \(count) Zügen zum Matt."
        // „Das gewinnt den Turm“ klänge, als fiele er mit diesem Zug.
        case .tactic(.wins(let victim, _, false)): "Damit \(voice.isPlayer ? "gewinnst du" : "gewinnt er") wenig später \(voice.other(victim, .accusative))."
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
        case .attacks(let kind, _, _): "Das greift \(voice.other(kind, .accusative)) an."
        case .openFile: "Der Turm bekommt dort eine offene Linie."
        case .trade(let kind): "Das tauscht \(voice.other(kind, .accusative)) ab."
        case .freePawn: "Das holt einen Bauern."
        case .pawnTension: "Das löst die Spannung zwischen den Bauern auf."
        case .center: "Das nimmt Raum im Zentrum."
        case .freesPassedPawn: "Das bringt \(voice.own(.pawn, .accusative)) der Umwandlung näher."
        case .activatesKing: "Das bringt \(voice.own(.king, .accusative)) näher ans Geschehen."
        case .activates(let kind): "Dort hat \(voice.own(kind, .nominative)) mehr Felder zur Auswahl."
        case .preventsMate: "Das verhindert das Matt."
        case .keeps(let kind): "So bleibt \(voice.own(kind, .nominative)) auf dem Brett."
        case .trades(let kind, let prize): "So gibt es für \(voice.own(kind, .accusative)) wenigstens \(German.own("ein", prize, .accusative))."
        case .keepsCastling: "So bleibt die Rochade möglich."
        case .next(let option): "Danach lässt sich \(option.text)."
        }
    }

    /// Dasselbe als Satzteil mit Partizip, passend zu „hast du …“ und „hättest du …“.
    private static func result(_ kind: Kind, _ voice: Voice) -> String {
        switch kind {
        case .mate(1): "sofort matt gesetzt"
        case .mate(let count), .tactic(.mate(let count)): "ein Matt in \(count) Zügen eingeleitet"
        case .tactic(.wins(let victim, _, _)): "\(voice.other(victim, .accusative)) gewonnen"
        case .tactic(.fork(_, _, let victim)): "zwei Ziele zugleich angegriffen und \(voice.other(victim, .accusative)) gewonnen"
        case .tactic(.promotes): "\(voice.own(.pawn, .accusative)) zur Umwandlung gebracht"
        case .recapture: "gleich zurückgeschlagen"
        case .escapesCheck: "das Schach abgewehrt"
        case .castles: "\(voice.own(.king, .accusative)) in Sicherheit gebracht"
        case .rescues(let kind): "\(voice.own(kind, .accusative)) aus der Gefahr gebracht"
        case .guards(let kind): "\(voice.own(kind, .accusative)) geschützt"
        case .check: "Schach gegeben"
        case .develops: "eine neue Figur ins Spiel gebracht"
        case .attacks(let kind, let square, .pawn): "mit dem Bauern \(voice.other(kind, .accusative)) auf \(square) angegriffen"
        case .attacks(let kind, let square, _): "\(voice.other(kind, .accusative)) auf \(square) angegriffen"
        case .openFile: "den Turm auf eine offene Linie gestellt"
        case .trade(let kind): "\(voice.other(kind, .accusative)) abgetauscht"
        case .freePawn: "einen Bauern gewonnen"
        case .pawnTension: "einen Bauerntausch eingeleitet"
        case .center: "mehr Raum im Zentrum gewonnen"
        case .freesPassedPawn: "\(voice.own(.pawn, .accusative)) der Umwandlung näher gebracht"
        case .activatesKing: "\(voice.own(.king, .accusative)) näher ans Geschehen gebracht"
        case .activates(let kind): "\(voice.own(kind, .dative)) mehr Bewegungsfreiheit verschafft"
        case .preventsMate: "das Matt verhindert"
        case .keeps(let kind): "\(voice.own(kind, .accusative)) behalten"
        case .trades(let kind, let prize) where kind == prize: "\(voice.own(kind, .accusative)) wenigstens abgetauscht"
        case .trades(let kind, let prize): "für \(voice.own(kind, .accusative)) wenigstens \(German.own("ein", prize, .accusative)) bekommen"
        case .keepsCastling: "die Rochade weiter in der Hand gehabt"
        case .next(let option): option.text
        }
    }

    /// Für einen gespielten Zug: „Damit hast du den Läufer auf b4 angegriffen.“
    static func achieved(_ kind: Kind, _ voice: Voice, variant: Int) -> String {
        switch kind {
        // Ob der Gewinn dann wirklich kam, zeigt erst die weitere Partie.
        case .tactic(.wins(let victim, _, false)): return "Damit war \(voice.other(victim, .nominative)) kaum noch zu retten."
        case .tactic(.fork(_, _, let victim)):
            return "Damit \(voice.isPlayer ? "hast du" : "hat dein Gegner") zwei Ziele zugleich angegriffen. \(German.capitalized(voice.other(victim, .nominative))) war kaum noch zu retten."
        case .tactic(.promotes): return "Damit war \(voice.own(.pawn, .nominative)) kaum noch aufzuhalten."
        default: return "\(variant % 2 == 0 ? "Damit" : "So") \(voice.isPlayer ? "hast du" : "hat dein Gegner") \(result(kind, voice))."
        }
    }

    /// Für einen Zug, der nicht gespielt wurde: „Damit hättest du den Läufer auf b4 angegriffen.“
    /// Der Satz davor hat die ziehende Seite schon genannt, deshalb „er“ statt „dein Gegner“.
    /// `previous`: der Grund, den der Satz davor nennt.
    static func missed(_ kind: Kind, _ voice: Voice, variant: Int, after previous: Kind? = nil, isSecond: Bool? = nil) -> String {
        let isSecond = isSecond ?? (previous != nil)
        let could = voice.isPlayer ? "hättest du" : "hätte er"
        if case .next(let option) = kind { return "\(variant % 2 == 0 ? "Danach" : "Im nächsten Zug") \(could) \(option.text) können." }
        if case .tactic(.wins(let victim, _, false)) = kind {
            // „ihn“ nur, wenn die Figur gerade genannt wurde.
            let isNamed = if case .attacks(victim, _, _) = previous { true } else { false }
            return isSecond ? "Kurz darauf \(could) \(isNamed ? German.pronoun(victim, .accusative) : voice.other(victim, .accusative)) gewonnen." : "Damit \(could) wenig später \(voice.other(victim, .accusative)) gewonnen."
        }
        return "\(isSecond ? "Außerdem" : variant % 2 == 0 ? "Damit" : "So") \(could) \(result(kind, voice))."
    }

    /// Eindeutig genug, dass ein LLM nichts Wesentliches hinzufügen würde.
    static func isConcrete(_ kind: Kind?) -> Bool {
        switch kind {
        case .mate, .tactic, .recapture, .castles, .rescues, .guards, .develops: true
        default: false
        }
    }
}
