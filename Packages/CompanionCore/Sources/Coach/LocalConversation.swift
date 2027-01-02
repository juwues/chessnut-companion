import Analysis
import ChessDomain
import EngineKit

/// Die Texte zum Gespräch ohne LLM: Ursache, besserer Zug und Einwand aus `mistake`, dazu was danach käme.
extension LocalCoach {
    private static let me = Voice(isPlayer: true), opponent = Voice(isPlayer: false)

    public static func script(for situation: TalkSituation) -> ConversationScript {
        let facts = situation.facts, talk = situation.talk
        var answers: [TalkQuestion: CoachAnswer] = [.better: CoachAnswer(talk.better, on: facts.before.placement)]
        answers[.refutation] = refutation(facts)
        if let objection = talk.objection, let board = situation.study.retaliated(in: facts.before) { answers[.objection] = CoachAnswer(objection, on: board) }
        answers[.continuation] = continuation(facts, better: talk.better.text)
        return ConversationScript(problem: CoachAnswer(talk.problem, on: facts.after.placement), answers: answers)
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

    private static func continuation(_ facts: MoveFacts, better: String) -> CoachAnswer? {
        guard facts.best.count >= 3 else { return nil }
        var game = facts.before
        let course = Course(facts.best, in: facts.before, for: facts.side), steps = course.steps
        guard steps.count >= 3, let reply = StepPhrase(steps[1], reader: facts.side),
              (try? game.play(facts.best[0])) != nil, (try? game.play(facts.best[1])) != nil, let next = MovePhrase(facts.best[2], in: game),
              // Steht der Folgezug schon als Grund da, sagt die Antwort nichts Neues.
              !better.contains(next.infinitive),
              !(StepPhrase(steps[2], reader: facts.side).map { better.contains($0.clause()) } ?? false) else { return nil }
        let move = facts.best[2]
        func retakes(_ index: Int) -> Bool { steps[index].victim != nil && steps[index - 1].victim != nil && steps[index].move.to == steps[index - 1].move.to }
        let answer = retakes(1) ? "schlägt dein Gegner dann mit \(German.the(steps[1].piece, .dative)) zurück" : reply.clause(adverb: "dann")
        let plan = retakes(2) ? "mit \(German.the(steps[2].piece, .dative)) zurückschlagen" : next.infinitive
        return CoachAnswer(CoachMessage(text: "Am besten \(answer). Danach könntest du \(plan). \(merit(facts, course))",
                                        annotation: BoardAnnotation(arrows: [.init(from: move.from, to: move.to, tone: .good)])), on: game.placement)
    }

    /// Wozu der Folgezug gut ist, sonst wie es danach steht: Ein Zug ohne Sinn dahinter hilft niemandem.
    private static func merit(_ facts: MoveFacts, _ course: Course) -> String {
        let steps = course.steps, start = Motif.balance(facts.side, facts.before.placement)
        let left: Score = if case .mate(let count) = facts.scoreBefore, count > 1 { .mate(count - 1) } else { facts.scoreBefore }
        let found = Purpose.all(Array(facts.best.dropFirst(2)), score: left, in: steps[2].before)
        if case .mate = found.first { return Purpose.sentence(found[0], me) }
        // Wurde davor schon geschlagen, zählt die Bilanz: Zurückschlagen allein gewinnt nichts.
        if steps[2].victim != nil, steps[0].victim != nil || steps[1].victim != nil {
            return (steps[2].isQuiet ? course.trade(upTo: 2).flatMap(summary) : nil) ?? outlook(facts)
        }
        let purposes = found.filter { kind in
            switch kind {
            // „Das gibt Schach“ sagt noch nicht, was es bringt.
            case .check: false
            case .tactic: (course.finalBalance ?? start) > start
            default: true
            }
        }
        return (purposes.first(where: Purpose.isStrong) ?? purposes.first).map { Purpose.sentence($0, me) } ?? outlook(facts)
    }

    private static func outlook(_ facts: MoveFacts) -> String {
        facts.winBefore < 40 ? "Dein Gegner steht dann immer noch besser, aber nicht so klar wie nach deinem Zug." : standing(facts.scoreBefore)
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
        // Was als Grund für den besseren Zug schon dasteht oder auch der erste Zug geschafft hätte, ist kein Lob mehr.
        let told = (knowsBest && retry.move == first.best.first ? Purpose.advantages(first, me) : []) + Purpose.achieved(by: first)
        let purposes = Purpose.all([retry.move] + retry.reply, score: retry.scoreAfter, in: retry.before)
        let reason = settled(memory.situation, by: retry, purposes) ?? prize(retry, after: first)
            ?? purposes.first { !told.contains($0) && confirms($0, isShared: memory.situation.isShared) }.map(now) ?? standing(retry.winAfter)
        return CoachMessage(text: "\(opening) \(reason)",
                            annotation: BoardAnnotation(arrows: [.init(from: retry.move.from, to: retry.move.to, tone: .good)]))
    }

    /// Eine geschlagene Figur, es sei denn, der erste Zug hat dort auch schon geschlagen.
    private static func prize(_ retry: MoveFacts, after first: MoveFacts) -> String? {
        guard case .wins(let kind, let square, true) = Motif.find([retry.move] + retry.reply, score: retry.scoreAfter, in: retry.before),
              square != first.move.to else { return nil }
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

    /// Worum es in der Meldung ging, ist erledigt. Das zählt vor allem anderen, was der neue Zug leistet. `nil`, wenn die Variante es nicht belegt.
    private static func settled(_ situation: TalkSituation, by retry: MoveFacts, _ purposes: [Purpose.Kind]) -> String? {
        let course = Course([retry.move] + retry.reply, in: retry.before, for: retry.side), board = retry.before.placement
        switch situation.talk.stake {
        case .mate:
            if case .mate(let count) = retry.scoreAfter, count <= 0 { return nil }
            return "Das Matt ist abgewehrt."
        case .promotion: return retry.loss == nil ? "Der Bauer kommt so nicht durch." : nil
        case .chance(let square):
            // Nur, wenn sie wirklich weg ist: Was erst später fallen soll, hält genauerer Rechnung oft nicht stand.
            guard let kind = board[square]?.kind, retry.move.to == square, course.gain(above: Motif.balance(retry.side, board))?.index == 0 else { return nil }
            return "\(German.capitalized(German.the(kind, .nominative))) ist weg."
        case .taker(let square):
            return retry.move.to == square && retry.move == situation.facts.best.first ? "Diesmal schlägst du mit der richtigen Figur." : nil
        case .loss(let square):
            guard isSafe(square, after: retry, course), let kind = board[square]?.kind else { return nil }
            // Nur ein Feld, von dem schon die Rede war: Hat einer der beiden Züge die Figur bewegt, stand sie zwischendurch woanders.
            let isAlone = retry.after.placement.pieces.count { $0.piece == Piece(retry.side, kind) } == 1
            let hasMoved = [situation.facts.move.from, retry.move.from].contains(square)
            let its = me.own(kind, .accusative) + (isAlone || hasMoved ? "" : " auf \(square)")
            // Was dabei außerdem in Sicherheit kommt, hätte der Spieler oft selbst geschafft. Neu ist, worum es in der Meldung ging.
            if let other = Attacks.endangered(retry.side, in: board).first, other != square, let rescued = board[other]?.kind, rescued != kind,
               purposes.contains(.rescues(rescued)) || purposes.contains(.guards(rescued)) {
                return "So rettest du nicht nur \(me.own(rescued, .accusative)), sondern auch \(its)."
            }
            return "So verlierst du \(its) nicht."
        case .cover(let square):
            guard let kind = board[square]?.kind, retry.after.placement[square] == board[square],
                  Attacks.attackers(of: square, by: retry.side, in: retry.after.placement).count > Attacks.attackers(of: square, by: retry.side, in: board).count else { return nil }
            return "Jetzt ist \(me.own(kind, .nominative)) auf \(square) gedeckt."
        case nil: return nil
        }
    }

    /// Weder steht die Figur jetzt zum Schlagen da, noch geht sie in der Variante vom Brett. Auch nach einem Abtausch wäre „nicht verloren“ falsch.
    private static func isSafe(_ home: Square, after retry: MoveFacts, _ course: Course) -> Bool {
        let square = home == retry.move.from ? retry.move.to : home
        guard retry.loss == nil, course.steps.count > 1, course.keeps(home) else { return false }
        return !retry.after.legalMoves.contains { move in
            move.to == square && Course([move], in: retry.after, for: retry.side.opposite).steps.first.map { Course.exchange($0) > 0 } ?? false
        }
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
        let text = memory.retry == nil ? verdict(memory, reply, position, best.score, line, threat, next) : outcome(memory, reply, best.score, next)
        guard let text, !text.isEmpty else { return nil }
        return CoachAnswer(CoachMessage(text: text), on: game.placement).adding(to: memory.said)?.message
    }

    /// Nach einem guten zweiten Zug.
    private static func outcome(_ memory: TalkMemory, _ reply: PlayedMove, _ score: Score, _ next: String?) -> String? {
        let first = memory.situation.facts, win = WinProbability.percent(for: score)
        guard let retry = memory.retry, retry.move == first.best.first else { return next }
        if let objection = memory.situation.objection {
            let isCapture = first.before.placement[retry.move.to] != nil
            guard reply.move != objection.reply else {
                // „Zurückgeschlagen“ hat gleich der Spieler, zweimal hintereinander verwirrt es.
                let deed = isCapture && next?.contains("zurückschlagen") != true ? "Er hat zurückgeschlagen." : "Er hat geschlagen."
                return next.map { join(deed, $0) }
            }
            let hesitates = "Er hat nicht \(isCapture ? "zurückgeschlagen" : "geschlagen")"
            switch objection.score {
            case .mate(1): return join("\(hesitates), sonst wäre er jetzt matt.", next)
            case .mate(let count) where (2...Motif.longestMate).contains(count): return join("\(hesitates), sonst könntest du ihn matt setzen.", next)
            case let score where WinProbability.percent(for: score) >= win - 2: return join("\(hesitates), das hätte sich nicht gelohnt.", next)
            default: return next
            }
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
