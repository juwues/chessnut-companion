import Analysis
import ChessDomain
import EngineKit

/// Die Texte zum Gespräch ohne LLM: Ursache und besserer Zug aus `mistake`, dazu was danach käme.
extension LocalCoach {
    private static let me = Voice(isPlayer: true), opponent = Voice(isPlayer: false)

    public static func script(for situation: TalkSituation) -> ConversationScript {
        let facts = situation.facts, talk = mistake(facts)
        var answers: [TalkQuestion: CoachAnswer] = [.better: CoachAnswer(better(facts, talk), on: facts.before.placement)]
        answers[.refutation] = refutation(facts)
        answers[.objection] = situation.objection.flatMap { answer(to: $0, facts, better: talk.better.text) }
        answers[.continuation] = continuation(facts, better: talk.better.text)
        return ConversationScript(problem: CoachAnswer(talk.problem, on: facts.after.placement), answers: answers)
    }

    /// Nennt die Ursache schon, was dem Spieler entging, ist sie nicht noch einmal der Grund für den besseren Zug.
    private static func better(_ facts: MoveFacts, _ talk: MistakeTalk) -> CoachMessage {
        let missed: PieceKind?
        switch problem(facts, me).lapse {
        case .missesPiece(let kind): missed = kind
        case .missesMate: missed = nil
        default: return talk.better
        }
        guard let best = facts.best.first, let phrase = MovePhrase(best, in: facts.before) else { return talk.better }
        let news = Purpose.advantages(facts, me).filter { kind in
            switch kind {
            case .mate: false
            case .tactic(.wins(missed, _, _)), .tactic(.fork(_, _, missed)): false
            default: true
            }
        }
        let variant = MovePhrase.variant(best, of: 2)
        let reasons = news.enumerated().map { Purpose.missed($1, me, variant: variant, isSecond: $0 > 0) }.joined(separator: " ")
        let statement = phrase.better(me, variant: MovePhrase.variant(best, of: MovePhrase.betterVariants))
        return CoachMessage(text: CoachText.join([statement, reasons]), annotation: talk.better.annotation)
    }

    // MARK: - Wie der Gegner den Zug bestraft

    /// Ob die Ursache nennt, was der Gegner gewinnt, aber nicht wie.
    static func namesGain(_ facts: MoveFacts) -> Bool {
        switch problem(facts, me).lapse {
        case .allowsMate: true
        case .losesPiece: if case .wins(_, _, false) = facts.loss { true } else { false }
        default: false
        }
    }

    static func leavesWayOpen(_ facts: MoveFacts) -> Bool { namesGain(facts) || problem(facts, me).lapse == .unclear }

    private static func refutation(_ facts: MoveFacts) -> CoachAnswer? {
        guard let first = facts.reply.first else { return nil }
        let arrow = BoardAnnotation(arrows: [.init(from: first.from, to: first.to, tone: .bad)])
        func answer(_ text: String) -> CoachAnswer { CoachAnswer(CoachMessage(text: text, annotation: arrow), on: facts.after.placement) }

        guard namesGain(facts) else {
            // „Er gibt Schach“ erklärt noch nicht, warum er danach besser steht.
            guard let phrase = MovePhrase(first, in: facts.after, opponent),
                  let purpose = Purpose.all(facts.reply, score: facts.scoreAfter.negated, in: facts.after).first(where: explains) else { return nil }
            return answer("Am stärksten wäre für ihn jetzt, \(phrase.toInfinitive). \(Purpose.sentence(purpose, opponent))")
        }
        var game = facts.after
        guard let start = MovePhrase(first, in: game, opponent), let played = try? game.play(first) else { return nil }
        let opening = "Er kann \(start.infinitive)"
        if game.outcome?.winner != nil { return answer("\(opening). Das ist matt.") }
        guard facts.reply.count >= 3 else { return nil }
        let intro = opening + (played.isCheck ? " und gibt damit Schach." : ".")
        guard let mine = MovePhrase(facts.reply[1], in: game), (try? game.play(facts.reply[1])) != nil,
              let then = MovePhrase(facts.reply[2], in: game, opponent) else { return nil }
        let victim = game.placement[facts.reply[2].to]?.kind
        guard (try? game.play(facts.reply[2])) != nil else { return nil }
        let middle = "\(mine.ifYou), kann er \(then.infinitive)."
        let end: String? = switch facts.loss {
        case .mate: game.outcome?.winner != nil ? "Das ist matt." : "Dein König kommt dann nicht mehr davon."
        case .wins(let kind, _, _) where kind != victim: "Damit hat er es auf \(me.own(kind, .accusative)) abgesehen."
        default: nil
        }
        return answer(CoachText.join([intro + " " + middle, end]))
    }

    /// Gründe, die für sich allein erklären, was der Zug dem Gegner bringt.
    private static func explains(_ kind: Purpose.Kind) -> Bool {
        switch kind {
        case .attacks, .castles, .develops, .freePawn, .rescues, .guards, .openFile, .center, .freesPassedPawn, .tactic: true
        default: false
        }
    }

    // MARK: - Nach dem besseren Zug

    private static func answer(to objection: Objection, _ facts: MoveFacts, better: String) -> CoachAnswer? {
        guard let next = objection.line.first, let phrase = MovePhrase(next, in: objection.after),
              let best = facts.best.first, let lost = best.promotion ?? facts.before.placement[best.from]?.kind,
              // Trägt der Zug das Zurückschlagen nicht, gibt es nichts zu beruhigen.
              WinProbability.percent(for: objection.score) >= facts.winBefore - 10 else { return nil }
        // Steht der Folgezug schon als Grund für den besseren Zug da, zählt hier nur noch, was dabei herauskommt.
        var plan: String? = better.contains(phrase.infinitive) ? nil : "Dafür kannst du \(phrase.infinitive)."
        let outcome: String
        if case .mate(let count) = objection.score, (1...Motif.longestMate).contains(count) {
            plan = "Dafür kannst du \(phrase.infinitive)."
            outcome = count == 1 ? "Das ist matt." : "Das führt in \(count) Zügen zum Matt."
        } else {
            let win = WinProbability.percent(for: objection.score)
            switch settled(objection, facts) {
            case let balance? where balance > 0: outcome = "Am Ende hast du mehr gewonnen als verloren."
            case .some: outcome = "Am Ende ist das ein fairer Tausch."
            // Der Ausgleich kommt erst spät. Dass er kommt, zeigt nur die Bewertung.
            case nil where win >= 65: outcome = "Du stehst danach trotzdem klar besser."
            case nil where win >= 45: outcome = "Schlechter als dein Gegner stehst du danach trotzdem nicht."
            case nil: return nil
            }
        }
        return CoachAnswer(CoachMessage(text: ["\(German.capitalized(me.own(lost, .nominative))) ist dann weg.", plan, outcome].compactMap(\.self).joined(separator: " "),
                                        annotation: BoardAnnotation(arrows: [.init(from: next.from, to: next.to, tone: .good)])),
                           on: objection.after.placement)
    }

    /// Materialbilanz gegenüber der Stellung vor dem besseren Zug, sobald nicht mehr geschlagen wird. `nil`, wenn etwas fehlt.
    private static func settled(_ objection: Objection, _ facts: MoveFacts) -> Int? {
        let start = Motif.balance(facts.side, facts.before.placement)
        var game = objection.after, balances: [Int] = []
        for move in objection.line.prefix(7) {
            guard let played = try? game.play(move) else { break }
            balances.append(Motif.balance(facts.side, game.placement) - start)
            // Ein stiller Zug beendet die Abfolge, aber erst, wenn auch die Antwort nichts mehr schlägt.
            if balances.count >= 3, !played.isCapture, balances.suffix(3).allSatisfy({ $0 == balances.last }) { break }
        }
        guard balances.count >= 2, let end = balances.last, balances[balances.count - 2] == end, end >= 0 else { return nil }
        return end
    }

    private static func continuation(_ facts: MoveFacts, better: String) -> CoachAnswer? {
        guard facts.best.count >= 3 else { return nil }
        var game = facts.before
        guard (try? game.play(facts.best[0])) != nil, let reply = MovePhrase(facts.best[1], in: game, opponent),
              (try? game.play(facts.best[1])) != nil, let next = MovePhrase(facts.best[2], in: game), !better.contains(next.infinitive) else { return nil }
        let board = game.placement, move = facts.best[2]
        guard (try? game.play(move)) != nil else { return nil }
        let end = game.outcome?.winner != nil ? " Das wäre matt." : ""
        return CoachAnswer(CoachMessage(text: "Seine beste Antwort wäre, \(reply.toInfinitive). Dann könntest du \(next.infinitive).\(end)",
                                        annotation: BoardAnnotation(arrows: [.init(from: move.from, to: move.to, tone: .good)])), on: board)
    }

    // MARK: - Reaktion auf den neuen Zug

    /// Bestätigt den Zug nach dem Zurücknehmen. `nil`, wenn es dazu nichts Gutes zu sagen gibt.
    public static func reaction(to retry: MoveFacts, after memory: TalkMemory) -> CoachMessage? {
        guard retry.after.outcome == nil else { return nil }
        let first = memory.situation.facts, knowsBest = memory.asked.contains(.better)
        let opening: String
        if retry.move == first.best.first {
            opening = knowsBest ? "Genau." : "Stark, den hast du selbst gefunden."
        } else {
            switch retry.judgement {
            case .best, .good: opening = knowsBest && retry.winBefore - retry.winAfter <= 2 ? "Das ist genauso gut." : "Das ist ein guter Zug."
            case .inaccuracy where retry.winAfter >= first.winAfter + 5: opening = "Das ist besser als vorhin."
            default: return nil
            }
        }
        // Was als Grund für den besseren Zug schon dasteht, ist keiner mehr für die Bestätigung.
        let told = knowsBest && retry.move == first.best.first ? Purpose.advantages(first, me) : []
        let reason = prize(retry) ?? solved(first, by: retry) ?? Purpose.all([retry.move] + retry.reply, score: retry.scoreAfter, in: retry.before)
            .first { !told.contains($0) && confirms($0, isShared: memory.situation.isShared) }.map(now) ?? standing(retry.winAfter)
        return CoachMessage(text: "\(opening) \(reason)",
                            annotation: BoardAnnotation(arrows: [.init(from: retry.move.from, to: retry.move.to, tone: .good)]))
    }

    /// Eine geschlagene Figur ist der beste Grund, auch wenn davon schon die Rede war: Jetzt ist es passiert.
    private static func prize(_ retry: MoveFacts) -> String? {
        guard case .wins(let kind, _, true) = Motif.find([retry.move] + retry.reply, score: retry.scoreAfter, in: retry.before) else { return nil }
        return "\(German.capitalized(German.the(kind, .nominative))) ist weg."
    }

    /// Ohne greifbaren Grund, was der Zug wert ist.
    private static func standing(_ win: Double) -> String {
        switch win {
        case 60...: "Damit bleibst du im Vorteil."
        case 40...: "So bleibt die Partie offen."
        default: "So bleibst du im Spiel."
        }
    }

    /// Die Gefahr aus dem Gespräch ist gebannt.
    private static func solved(_ first: MoveFacts, by retry: MoveFacts) -> String? {
        guard retry.loss == nil else { return nil }
        switch problem(first, me).lapse {
        case .allowsMate: return "Das Matt ist abgewehrt."
        case .allowsPromotion: return "Der Bauer kommt so nicht durch."
        case .losesPiece(let kind): return isKept(kind, retry) ? "So verlierst du \(me.own(kind, .accusative)) nicht." : nil
        case .allowsFork:
            guard case .fork(_, _, let kind) = first.loss, isKept(kind, retry) else { return nil }
            return "So verlierst du \(me.own(kind, .accusative)) nicht."
        case .missesMate, .missesPiece, .unclear: return nil
        }
    }

    /// Auch ein Abtausch nimmt die Figur vom Brett, dann wäre „nicht verloren“ falsch.
    private static func isKept(_ kind: PieceKind, _ facts: MoveFacts) -> Bool {
        var game = facts.after
        for move in facts.reply.prefix(10) {
            if let piece = game.placement[move.to], piece.side == facts.side, piece.kind == kind { return false }
            guard (try? game.play(move)) != nil else { break }
        }
        return true
    }

    /// Zu zweit verrät der Coach nicht, was der Spieler als Nächstes vorhat.
    private static func confirms(_ kind: Purpose.Kind, isShared: Bool) -> Bool {
        switch kind {
        case .rescues, .guards, .castles, .develops, .freePawn, .openFile, .center, .trade: true
        case .mate, .tactic, .attacks: !isShared
        default: false
        }
    }

    private static func now(_ kind: Purpose.Kind) -> String {
        switch kind {
        case .mate(let count): "Das führt in \(count) Zügen zum Matt."
        case .tactic(.wins(let victim, _, _)): "\(German.capitalized(German.the(victim, .nominative))) ist jetzt kaum noch zu retten."
        case .tactic(.fork): "Du greifst zwei Ziele zugleich an."
        case .tactic(.promotes): "Dein Bauer ist kaum noch aufzuhalten."
        default: Purpose.achieved(kind, me, variant: 0)
        }
    }

    // MARK: - Abrundung nach dem Gegenzug

    /// `game`: Stellung nach dem Gegenzug. `threat`: was der Gegner täte, wenn der Spieler aussetzte; nur gefragt, wenn er bei seinem Zug geblieben ist.
    /// `nil`, wenn es nichts Belegbares zu sagen gibt.
    public static func conclusion(_ memory: TalkMemory, in game: ChessGame, evaluation: PositionEvaluation, threat: PositionEvaluation?) -> CoachMessage? {
        guard !memory.situation.isShared, let reply = game.lastMove, let best = evaluation.best, let position = ChessGame(fen: game.fen) else { return nil }
        let line = best.pv.compactMap(ChessMove.init(uci:)), next = outlook(line, best.score, in: position, after: reply)
        let text = memory.retry == nil ? verdict(memory, reply, position, best.score, line, threat, next) : outcome(memory, reply, best.score, line, next)
        guard let text, !text.isEmpty else { return nil }
        return CoachAnswer(CoachMessage(text: text), on: game.placement).adding(to: memory.said)?.message
    }

    /// Nach einem guten zweiten Zug.
    private static func outcome(_ memory: TalkMemory, _ reply: PlayedMove, _ score: Score, _ line: [ChessMove], _ next: String?) -> String? {
        let first = memory.situation.facts, win = WinProbability.percent(for: score)
        guard let retry = memory.retry, retry.move == first.best.first else { return next }
        if let objection = memory.situation.objection {
            let isCapture = first.before.placement[retry.move.to] != nil
            guard reply.move != objection.reply else {
                // „Zurückgeschlagen“ hat gleich der Spieler, zweimal hintereinander verwirrt es.
                let deed = isCapture && next?.contains("zurückschlagen") != true ? "Er hat zurückgeschlagen." : "Er hat geschlagen."
                return join(deed, next ?? "Das war eingeplant.")
            }
            let hesitates = "Er hat nicht \(isCapture ? "zurückgeschlagen" : "geschlagen")"
            switch objection.score {
            case .mate(1): return join("\(hesitates), sonst wäre er jetzt matt.", next)
            case .mate(let count) where (2...Motif.longestMate).contains(count): return join("\(hesitates), sonst könntest du ihn matt setzen.", next)
            case let score where WinProbability.percent(for: score) >= win - 2: return join("\(hesitates), das hätte sich nicht gelohnt.", next)
            default: return next
            }
        }
        if memory.asked.contains(.continuation), first.best.count >= 3, reply.move == first.best[1], line.first == first.best[2] {
            return MovePhrase.variant(reply.move, of: 2) == 0 ? "Mit dieser Antwort war zu rechnen. Du weißt schon, wie es weitergeht."
                : "Damit hast du gerechnet. Dein nächster Zug steht schon fest."
        }
        return next
    }

    /// Der Spieler ist bei seinem Zug geblieben: Hat der Gegner ihn bestraft oder die Gelegenheit verpasst?
    private static func verdict(_ memory: TalkMemory, _ reply: PlayedMove, _ game: ChessGame, _ score: Score, _ line: [ChessMove],
                                _ threat: PositionEvaluation?, _ next: String?) -> String? {
        let first = memory.situation.facts, lapse = problem(first, me).lapse, win = WinProbability.percent(for: score)
        if case .missesPiece(let kind) = lapse {
            // Hier war nichts zu bestrafen, nur eine Gelegenheit offen.
            if case .wins(kind, _, _) = Motif.find(line, score: score, in: game) { return "Die Gelegenheit ist noch da: Du kannst \(German.the(kind, .accusative)) immer noch gewinnen." }
            return next
        }
        if lapse == .missesMate { return next }
        let isPunished = reply.move == first.reply.first || win < first.winAfter + 8
        guard isPunished else {
            guard let loss = first.loss, loss != .promotes else {
                return win >= first.winBefore - 5 ? "Das hat dein Gegner nicht ausgenutzt. Du stehst wieder so gut wie vorher." : next
            }
            guard let answer = threat?.best, let turned = flipped(game) else { return next }
            let motif = Motif.find(answer.pv.compactMap(ChessMove.init(uci:)), score: answer.score, in: turned)
            let danger: PieceKind = switch loss { case .wins(let kind, _, _), .fork(_, _, let kind): kind; default: .king }
            let isOpen = switch motif {
            case .mate: danger == .king
            case .wins(danger, _, _), .fork(_, _, danger): true
            default: false
            }
            if isOpen { return "Dein Gegner hat das übersehen. Pass aber weiter auf \(me.own(danger, .accusative)) auf." }
            // Droht inzwischen etwas anderes, wäre Entwarnung falsch.
            let isCalm = motif == nil && WinProbability.percent(for: answer.score.negated) >= win - 10
            return isCalm ? "Dein Gegner hat das übersehen, die Gefahr ist vorbei." : join("Dein Gegner hat das übersehen.", next ?? "Ganz vorbei ist die Gefahr aber nicht.")
        }
        switch first.loss {
        case .mate:
            if case .mate(let count) = score, count < 0 { return "Jetzt wird es eng für deinen König. Mach es deinem Gegner so schwer wie möglich." }
        case .wins(let kind, _, _):
            let before = Placement(fen: reply.fenBefore)
            if reply.isCapture, before?[reply.move.to]?.kind == kind { return join("\(German.capitalized(me.own(kind, .nominative))) ist weg.", next) }
            if reply.move == first.reply.first { 
                // Ein Rat zu einer anderen Figur würde davon ablenken.
                let isUrgent = switch Purpose.find(line, score: score, in: game) { case .mate, .tactic, .recapture: true; default: line.first?.to == reply.move.to }
                let isAbout = switch Purpose.find(line, score: score, in: game) { case .rescues(kind), .guards(kind): true; default: false }
                return join("Er hat es auf \(me.own(kind, .accusative)) abgesehen.",
                            isAbout ? "Bring \(German.pronoun(kind, .accusative)) in Sicherheit." : isUrgent ? next : nil)
            }
        case .fork(_, _, let kind):
            if reply.move == first.reply.first { return join("Da ist der Doppelangriff, \(me.own(kind, .nominative)) ist kaum noch zu retten.", next) }
        case .promotes, nil: break
        }
        return next
    }

    /// Was jetzt zählt, ohne den Zug zu nennen. Nur eindeutige Fälle, alles andere wäre ein ungefragter Tipp.
    private static func outlook(_ line: [ChessMove], _ score: Score, in game: ChessGame, after reply: PlayedMove) -> String? {
        guard let move = line.first else { return nil }
        let purpose = Purpose.find(line, score: score, in: game)
        switch purpose {
        case .mate(1): return "Jetzt kannst du matt setzen."
        case .mate(let count): return "Jetzt hast du ein Matt in \(count) Zügen auf dem Brett."
        case _ where reply.isCapture && move.to == reply.move.to: return "Jetzt kannst du zurückschlagen."
        case .tactic(.wins(let victim, _, let isImmediate)):
            // Kommt der Gewinn erst später, hängt er an der Tiefe der Suche. Ein Fingerzeig verspricht nicht zu viel.
            return isImmediate ? "Jetzt kannst du \(German.the(victim, .accusative)) schlagen." : "Behalte jetzt \(German.the(victim, .accusative)) deines Gegners im Auge."
        case .tactic(.fork): return "Jetzt kannst du zwei Ziele zugleich angreifen."
        case .tactic(.promotes): return "Dein Bauer ist jetzt kaum noch aufzuhalten."
        case .rescues(let kind), .guards(let kind): return "Kümmere dich jetzt um \(me.own(kind, .accusative))."
        case .castles: return "Jetzt ist ein guter Moment, deinen König in Sicherheit zu bringen."
        case .develops: return "Hol als Nächstes eine weitere Figur ins Spiel."
        default: return nil
        }
    }

    private static func join(_ first: String, _ second: String?) -> String { [first, second].compactMap(\.self).joined(separator: " ") }

    /// Dieselbe Stellung mit dem Gegner am Zug, um seine Drohung zu prüfen. `nil` bei Schach.
    public static func flipped(_ game: ChessGame) -> ChessGame? { FactPack.flipped(game) }
}
