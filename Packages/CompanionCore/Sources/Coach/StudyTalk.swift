import Analysis
import ChessDomain
import EngineKit
import Foundation

/// Texte aus dem, was `Study` nachgerechnet hat: Die Ursache nennt den Weg, der bessere Zug einen neuen Grund,
/// und auf „Und wenn er zurückschlägt?“ gibt es eine Antwort.
extension LocalCoach {
    // MARK: - Schwacher Zug

    public static func mistake(_ facts: MoveFacts, study: Study) -> MistakeTalk {
        let facts = facts.checked(by: study)
        let voice = Voice(isPlayer: true), found = problem(facts, voice), cause = cause(facts, found), better = better(facts, study, cause)
        var annotation = found.annotation
        if annotation == .none, cause.isThreat, let threat = facts.reply.first { annotation = arrow(threat, .bad) }
        return MistakeTalk(teaser: found.teaser, problem: CoachMessage(text: cause.text, annotation: annotation),
                           better: better.message, isConcrete: cause.kind != .general,
                           objection: facts.best.first == facts.move ? nil : objection(study, in: facts.before),
                           leavesWayOpen: cause.text == found.text && leavesWayOpen(facts), stake: cause.stake ?? better.cover.map { .cover($0) })
    }

    private enum CauseKind { case mate, loss, missed, wrongTaker, tempo, general }

    private struct Cause {
        var kind: CauseKind
        var text: String
        var stake: Stake?
        /// Der Gegner hat jetzt etwas Gutes, statt dass man selbst etwas ausgelassen hat.
        var isThreat: Bool { kind != .missed && kind != .general }
    }

    private static func cause(_ facts: MoveFacts, _ found: Problem) -> Cause {
        let me = facts.side
        let reply = Course(facts.reply, in: facts.after, for: me.opposite)
        let start = Motif.balance(me, facts.before.placement)
        let best = Course(facts.best, in: facts.before, for: me)
        let prize = best.gain(above: start)
        // Genau dort hat der Spieler geschlagen: Ausgelassen hat er nichts, höchstens die falsche Figur genommen.
        let isTaken = prize?.step.move.to == facts.move.to && facts.before.placement[facts.move.to] != nil
        let chance = isTaken ? nil : prize
        let loses = reply.gain(above: -start)
        func missed(_ kind: PieceKind, on square: Square) -> Cause {
            Cause(kind: .missed, text: "Du hast eine Chance ausgelassen: \(German.capitalized(German.the(kind, .nominative))) auf \(square) war zu haben.",
                  stake: .chance(on: square))
        }
        func losing(_ text: String, at index: Int?) -> Cause {
            Cause(kind: .loss, text: text, stake: index.flatMap(reply.origin).map { .loss(of: $0 == facts.move.to ? facts.move.from : $0) })
        }
        // Beides kann stimmen: selbst etwas ausgelassen und dem Gegner etwas erlaubt. Es zählt, was mehr ausmacht.
        let gained = best.finalBalance.map { $0 - start } ?? 0, lost = loses == nil ? 0 : reply.finalBalance.map { $0 + start } ?? 0
        if found.lapse != .allowsMate, found.lapse != .missesMate, let chance, let kind = chance.step.victim,
           Motif.value(kind) >= 3, gained >= lost || chance.index == 0 && Motif.value(kind) >= Motif.value(loses?.step.victim ?? .pawn) {
            return missed(kind, on: chance.step.move.to)
        }
        if isTaken, prize?.index == 0, let kind = prize?.step.victim, found.lapse != .allowsMate {
            let threat = reply.steps.first.flatMap { $0.isCheck || $0.victim != nil || !StepPhrase.targets(of: $0).isEmpty ? StepPhrase($0, reader: me) : nil }
            return Cause(kind: .wrongTaker, text: [wrongTaker(of: kind, facts, Voice(isPlayer: true)), threat.map { "Jetzt kann dein Gegner \($0.infinitive)." }]
                .compactMap(\.self).joined(separator: " "), stake: .taker(on: facts.move.to))
        }
        // Wo der Gegner sich holt, was `problem` verloren gibt.
        let victim: Int? = switch facts.loss {
        case .wins(let kind, _, _), .fork(_, _, let kind): reply.steps.firstIndex { $0.side != me && $0.victim == kind }
        default: nil
        }
        switch found.lapse {
        case .allowsMate:
            guard reply.steps.count > 1, let first = reply.steps.first, let phrase = StepPhrase(first, reader: me) else { return Cause(kind: .mate, text: found.text, stake: .mate) }
            return Cause(kind: .mate, text: "\(found.text) Zuerst \(phrase.clause(again: true, isLast: true)).", stake: .mate)
        case .missesMate: return Cause(kind: .missed, text: found.text)
        case .allowsPromotion: return Cause(kind: .loss, text: found.text, stake: .promotion)
        case .allowsFork: return losing(found.text, at: victim)
        case .losesPiece, .missesPiece, .unclear: break
        }

        if let end = reply.settled(above: -start), end <= 6 {
            if end == 0, let kind = reply.steps[0].victim, let text = loss(reply, facts, kind) { return losing(text, at: 0) }
            if let prize = reply.prize(upTo: end), let text = path(reply, to: prize.index, settled: end, facts) { return losing(text, at: prize.index) }
        }
        if case .wins(let kind, let square, false) = facts.loss,
           let index = reply.steps.firstIndex(where: { $0.side != me && $0.victim == kind && $0.move.to == square }),
           let text = path(reply, to: index, settled: nil, facts) { return losing(text, at: index) }
        if case .losesPiece = found.lapse { return losing(found.text, at: victim) }

        if let chance, let kind = chance.step.victim { return missed(kind, on: chance.step.move.to) }
        if case .wins(let kind, let square, _) = Motif.find(facts.best, score: facts.scoreBefore, in: facts.before), square != facts.move.to { return missed(kind, on: square) }
        // Droht dasselbe auch nach dem besseren Zug, erklärt es den Unterschied nicht.
        if let first = reply.steps.first, let phrase = StepPhrase(first, reader: me), let better = best.steps.first {
            let targets = StepPhrase.targets(of: first).map(\.square)
            let same = Course([better.move, first.move], in: facts.before, for: me).steps.dropFirst().first.map { StepPhrase.targets(of: $0).map(\.square) } ?? []
            if !Set(targets).subtracting(same).isEmpty {
                return Cause(kind: .tempo, text: "Jetzt kann dein Gegner \(phrase.infinitive). \(found.text)")
            }
        }
        if facts.before.placement[facts.move.from]?.kind == .king,
           let check = reply.steps.prefix(3).first(where: { $0.side != me && $0.isCheck }), let phrase = StepPhrase(check, reader: me) {
            return Cause(kind: .tempo, text: "Dort steht dein König unsicherer. \(check.move == facts.reply.first ? "Gleich" : "Bald") \(phrase.clause(isLast: true)).")
        }
        if let best = facts.best.first, Purpose.losesCastling(facts, facts.move), !Purpose.losesCastling(facts, best) {
            return Cause(kind: .tempo, text: "Damit kannst du mit deinem König nicht mehr rochieren. \(found.text)")
        }
        return Cause(kind: .general, text: found.text)
    }

    /// Der Gegner schlägt sofort: warum das geht und was man dafür bekommt.
    private static func loss(_ reply: Course, _ facts: MoveFacts, _ kind: PieceKind) -> String? {
        let step = reply.steps[0], voice = Voice(isPlayer: true)
        var played = facts.before
        guard let move = try? played.play(facts.move), let phrase = StepPhrase(step, reader: facts.side) else { return nil }
        if move.isCapture, step.move.to == facts.move.to, let victim = facts.before.placement[facts.move.to]?.kind {
            let ending = Motif.value(victim) < Motif.value(kind) ? " Für \(German.own("dein", kind, .accusative)) bekommst du nur \(German.own("ein", victim, .accusative))." : ""
            return "Jetzt kann dein Gegner \(phrase.infinitive).\(ending)"
        }
        let text = loss(of: kind, on: step.move.to, facts, voice)
        return kind == .pawn ? text.replacingOccurrences(of: "Dein Bauer", with: "Dein Bauer auf \(step.move.to)")
            .replacingOccurrences(of: "deinen Bauern", with: "deinen Bauern auf \(step.move.to)") : text
    }

    /// „mit den richtigen Zügen“ ausbuchstabiert: womit es anfängt und womit es endet.
    /// `end`: wo der Verlust feststeht. `nil`, wenn sich das in der Variante nicht zeigt.
    private static func path(_ reply: Course, to index: Int, settled end: Int?, _ facts: MoveFacts) -> String? {
        let me = facts.side
        guard let first = reply.steps.first, let opening = StepPhrase(first, reader: me), let last = StepPhrase(reply.steps[index], reader: me) else { return nil }
        var sentences = ["Jetzt kann dein Gegner \(opening.infinitive)."]
        // Ein stiller Zwischenzug erklärt nichts, ein Schach, Schlagzug oder Angriff schon.
        let middle = index == 4 ? reply.steps[2] : nil
        let isTelling = middle.map { $0.isCheck || $0.victim != nil || !StepPhrase.targets(of: $0).isEmpty } ?? false
        if let middle, isTelling, let phrase = StepPhrase(middle, reader: me) { sentences.append("Dann \(phrase.clause(again: true)).") }
        if index > 1 {
            // Holt er sich, was gerade selbst geschlagen hat, wäre „danach schlägt er deine Dame auf e1“ ohne den eigenen Zug ein Rätsel.
            let mine = reply.steps[index - 1], isLured = mine.move.to == reply.steps[index].move.to && mine.victim != nil
            if isLured, let own = StepPhrase(mine, reader: me) {
                sentences.append("\(German.capitalized(own.clause(isPlain: true))), schlägt er mit \(German.the(reply.steps[index].piece, .dative)) \(German.own("dein", mine.piece, .accusative)).")
            } else {
                sentences.append("\(index == 2 || isTelling ? "Danach" : "Wenig später") \(last.clause(again: true, isLast: true)).")
            }
        }
        // Schlägt unterwegs auch der Spieler, sagt erst die Bilanz, was es kostet.
        let stop = reply.steps.indices.first { $0 > index && reply.steps[$0].isQuiet || $0 == end }
        guard let end = stop ?? end, var trade = reply.trade(upTo: end) else { return sentences.joined(separator: " ") }
        var played = facts.before
        if let move = try? played.play(facts.move), move.isCapture { trade.lose(facts.before.placement[facts.move.to]?.kind ?? .pawn) }
        // Nur die eben genannte Figur ist weg: Das steht schon da. Nach eigenen Schlagzügen dazwischen ist es nicht mehr offensichtlich.
        let answered = reply.steps[...end].contains { $0.side == me && $0.victim != nil }
        if trade.value > 0, let won = trade.wonText(queen: "deine Dame"), answered || trade.lostText() != nil || !trade.isOnly(reply.steps[index].victim ?? .king) {
            sentences.append(trade.lostText(queen: "die Dame").map { "Unterm Strich gibst du \(won) für \($0)." } ?? "Unterm Strich verlierst du \(won).")
        }
        return sentences.joined(separator: " ")
    }

    // MARK: - Besserer Zug

    /// `cover`: die Figur, um deren Deckung es dabei geht.
    private static func better(_ facts: MoveFacts, _ study: Study, _ cause: Cause) -> (message: CoachMessage, cover: Square?) {
        let voice = Voice(isPlayer: true)
        guard let best = facts.best.first, best != facts.move, let phrase = MovePhrase(best, in: facts.before, voice) else {
            return (CoachMessage(text: "Einen besseren Zug gab es hier nicht."), nil)
        }
        let statement = phrase.better(voice, variant: MovePhrase.variant(best, of: MovePhrase.betterVariants))
        let variant = MovePhrase.variant(best, of: 2), course = Course(facts.best, in: facts.before, for: facts.side)
        let isCapture = facts.before.placement[best.to] != nil, start = Motif.balance(facts.side, facts.before.placement)
        let cure = cause.isThreat ? cure(facts, best) ?? { if case .loss(let home) = cause.stake { bargain(home, facts) } else { nil } }() : nil
        var reasons = [cure].compactMap { $0 }
        if case .mate = facts.loss, reasons.isEmpty, cause.isThreat { reasons.append(Purpose.missed(.preventsMate, voice, variant: variant)) }
        if best == course.steps.first?.move, course.steps.first?.isMate == true { reasons.append("Damit hättest du sofort matt gesetzt.") }
        else if cause.kind != .general, cause.kind != .wrongTaker { reasons += gain(course, start: start) }
        let advantages = Purpose.advantages(facts, voice).filter { !repeats($0, cause, isCured: cure != nil, isCapture: isCapture) }
        var previous: Purpose.Kind?
        for kind in advantages.filter(Purpose.isStrong) where reasons.count < 2 {
            reasons.append(Purpose.missed(kind, voice, variant: variant, after: previous, isSecond: !reasons.isEmpty))
            previous = kind
        }
        let next = facts.best.dropFirst().first.map { Study.Answer(move: $0, line: Array(facts.best.dropFirst(2)), score: study.bestScore) }
        if case .mate = facts.scoreBefore, reasons.isEmpty, let next, let text = answerText(next, best, facts) { reasons.append(text) }
        let cover = reasons.isEmpty ? cover(facts, best) : nil
        if let cover, let kind = facts.before.placement[cover]?.kind { reasons.append("Damit hättest du \(voice.own(kind, .accusative)) auf \(cover) gedeckt.") }
        if reasons.isEmpty, let answer = [plausible(study.retry, cause, facts, best), next].compactMap({ $0 }).lazy.compactMap({ answerText($0, best, facts) }).first { reasons.append(answer) }
        if reasons.isEmpty { reasons = advantages.filter { $0 != .check }.prefix(1).map { Purpose.missed($0, voice, variant: variant) } }
        // Dass nichts verloren geht, folgt schon aus der Ursache, sagt aber mehr als eine Zahl.
        if reasons.isEmpty, let safe = Purpose.advantages(facts, voice).first(where: Purpose.isSafety) { reasons = [Purpose.missed(safe, voice, variant: variant)] }
        // „Damit … Damit …“ klingt nach Aufzählung.
        if reasons.count > 1, reasons[0].hasPrefix("Damit") || reasons[0].hasPrefix("Dort") || reasons[0].hasPrefix("So "), reasons[1].hasPrefix("Damit ") {
            reasons[1] = "Außerdem" + reasons[1].dropFirst("Damit".count)
        }
        let text = reasons.isEmpty ? chances(facts) : reasons.prefix(2).joined(separator: " ")
        return (CoachMessage(text: CoachText.join([statement, text]), annotation: arrow(best, .good)), cover)
    }

    /// Die Drohung aus der Ursache, wenn der Gegner sie nach dem besseren Zug noch einmal versucht. Ein Zug, von dem nie die Rede war
    /// oder der jetzt nichts mehr schlägt, belegt nichts: So spielt niemand.
    private static func plausible(_ retry: Study.Answer?, _ cause: Cause, _ facts: MoveFacts, _ best: ChessMove) -> Study.Answer? {
        var next = facts.before
        guard cause.isThreat, let retry, (try? next.play(best)) != nil, facts.after.placement[retry.move.to]?.kind == next.placement[retry.move.to]?.kind
        else { return nil }
        return retry
    }

    /// Was schon in der Ursache, in der Abhilfe oder im Zug selbst steckt, ist kein weiterer Grund.
    private static func repeats(_ kind: Purpose.Kind, _ cause: Cause, isCured: Bool, isCapture: Bool) -> Bool {
        switch kind {
        case .keeps, .preventsMate: cause.isThreat
        case .rescues, .guards, .trades: isCured
        case .tactic(.wins(_, _, true)), .freePawn, .trade, .pawnTension: isCapture
        case .tactic, .mate: cause.kind == .missed
        default: false
        }
    }

    /// Ohne belegbaren Grund bleibt nur die Folge.
    private static func chances(_ facts: MoveFacts) -> String {
        let before = Int(facts.winBefore.rounded()), after = Int(facts.winAfter.rounded())
        return before - after < 3 ? smallDifference
            : "Der Vorteil zeigt sich erst einige Züge später. Deine Gewinnchance wäre bei \(before) % geblieben, jetzt sind es \(after) %."
    }

    /// Eine angegriffene eigene Figur, die der bessere Zug zusätzlich deckt und die das auch nötig hat.
    private static func cover(_ facts: MoveFacts, _ best: ChessMove) -> Square? {
        var next = facts.before
        let before = facts.before.placement, me = facts.side
        guard (try? next.play(best)) != nil else { return nil }
        let board = next.placement
        return Attacks.guarded(from: best.to, in: board).filter { square in
            before[square]?.side == me && !Attacks.attackers(of: square, by: me, in: before).contains(best.from)
                && Attacks.attackers(of: square, by: me.opposite, in: board).count >= max(1, Attacks.attackers(of: square, by: me, in: before).count)
        }.max { Motif.value(board[$0]?.kind ?? .pawn) < Motif.value(board[$1]?.kind ?? .pawn) }
    }

    /// Wodurch der bessere Zug das Problem löst.
    private static func cure(_ facts: MoveFacts, _ best: ChessMove) -> String? {
        var next = facts.before
        if case .mate = facts.scoreAfter, let threat = facts.reply.first, let kind = facts.after.placement[threat.from]?.kind {
            var other = facts.before
            guard (try? other.play(best)) != nil, !other.legalMoves.contains(threat) else { return nil }
            return "Dann hätte \(German.the(kind, .nominative)) nicht nach \(threat.to) gekonnt."
        }
        if let reply = Course(facts.reply, in: facts.after, for: facts.side).steps.first, reply.isCheck, reply.victim == nil {
            var other = facts.before
            guard (try? other.play(best)) != nil, (try? other.play(reply.move))?.isCheck != true else { return nil }
            return "Dann hätte dir \(German.the(reply.piece, .nominative)) auf \(reply.move.to) kein Schach geben können."
        }
        guard let threat = facts.reply.first, let victim = facts.after.placement[threat.to], victim.side == facts.side,
              let played = try? next.play(best), let mover = facts.before.placement[best.from] else { return nil }
        let before = facts.before.placement, board = next.placement
        // Wo die bedrohte Figur vor dem Zug stand.
        let home = threat.to == facts.move.to ? facts.move.from : threat.to
        let its = German.own("dein", victim.kind, .nominative), it = German.pronoun(victim.kind, .accusative)
        if best.from == home {
            if played.isCapture, let trade = bargain(home, facts) { return trade }
            return next.legalMoves.contains { $0.to == best.to } ? nil : "Dort hätte \(it) dein Gegner nicht schlagen können."
        }
        if best.to == threat.from, let attacker = facts.after.placement[threat.from]?.kind {
            return "Damit wäre \(German.the(attacker, .nominative)) weg gewesen, \(attacker == .queen ? "die" : "der") \(German.own("dein", victim.kind, .accusative)) bedroht."
        }
        let defends = Attacks.attackers(of: home, by: facts.side, in: board).contains(best.to)
            && !Attacks.attackers(of: home, by: facts.side, in: before).contains(best.from)
        if defends, home == threat.to { return mover.kind == victim.kind ? "Damit wäre \(its) auf \(home) gedeckt gewesen."
            : "Damit hätte \(German.own("dein", mover.kind, .nominative)) \(German.own("dein", victim.kind, .accusative)) auf \(home) gedeckt." }
        if home == threat.to, !next.legalMoves.contains(threat), !Attacks.attackers(of: home, by: facts.side.opposite, in: before).isEmpty {
            let its = German.own("dein", victim.kind, .accusative)
            if Attacks.attackers(of: home, by: facts.side.opposite, in: board).contains(threat.from) {
                // Die Figur greift noch an, darf aber nicht schlagen: Erst ist das Schach dran, oder sie ist jetzt gefesselt.
                return played.isCheck ? "Damit hättest du Schach gegeben. \(German.capitalized(its)) hätte dein Gegner dann nicht gleich schlagen können."
                    : "\(German.capitalized(its)) hätte dein Gegner dann nicht schlagen können."
            }
            return "Damit hättest du dem Angriff auf \(its) den Weg versperrt."
        }
        return nil
    }

    /// Die Figur, um die es in der Ursache geht, war nicht zu halten, aber zu tauschen.
    private static func bargain(_ home: Square, _ facts: MoveFacts) -> String? {
        guard let fate = Purpose.fate(of: home, facts), case .trades = fate else { return nil }
        return Purpose.missed(fate, Voice(isPlayer: true), variant: 1)
    }

    /// „Gibt dein Gegner dann mit dem Turm auf g8 Schach, ziehst du den König nach d7.“
    private static func answerText(_ retry: Study.Answer, _ best: ChessMove, _ facts: MoveFacts) -> String? {
        let course = Course([best, retry.move] + retry.line, in: facts.before, for: facts.side)
        guard course.steps.count > 2, let threat = StepPhrase(course.steps[1], reader: facts.side), let answer = StepPhrase(course.steps[2], reader: facts.side)
        else { return nil }
        // Nur eine Antwort, die erkennbar auf den Zug des Gegners eingeht, erklärt etwas.
        let step = course.steps[2], attacked = StepPhrase.targets(of: course.steps[1]).map(\.square)
        guard step.victim != nil || course.steps[1].isCheck || attacked.contains(step.move.from) else { return nil }
        return "\(German.capitalized(threat.clause(adverb: "dann"))), \(answer.clause())."
    }

    /// Was die ausgelassene Chance gebracht hätte: der Weg dorthin oder der neue Materialstand.
    private static func gain(_ course: Course, start: Int) -> [String] {
        guard let end = course.settled(above: start), end <= 6, let (index, prize) = course.prize(upTo: end) else { return [] }
        var result: [String] = []
        if index == 2, let first = course.steps.first, !Purpose.allows(prize.move, taking: prize.victim, in: first.after) {
            // Möglich macht ihn erst die Antwort des Gegners, also gehört sie dazu.
            if let reply = StepPhrase(course.steps[1], reader: course.side), let answer = StepPhrase(prize, reader: course.side) {
                result.append("\(German.capitalized(reply.clause(adverb: "dann", isLast: true))), \(answer.clause(isLast: true)).")
            }
        } else if index > 0, let option = MovePhrase(prize.move, in: prize.before) {
            result.append("\(index == 2 ? "Danach" : "Wenig später") hättest du \(option.infinitive) können.")
        }
        let stand = course.finalBalance ?? course.steps[end].balance
        if start < 0 {
            result.append(stand >= 0 ? "Damit hättest du deinen Rückstand an Figuren aufgeholt." : "Damit wäre dein Rückstand an Figuren kleiner geworden.")
        } else if start == 0, let trade = course.trade(upTo: end), trade.value > 0, let won = trade.wonText(queen: "eine Dame") {
            result.append(trade.lostText().map { "Unterm Strich hättest du \(won) für \($0) bekommen." } ?? "Damit hättest du \(won) mehr gehabt als dein Gegner.")
        } else if start > 0 {
            result.append("Damit hättest du deinen Vorsprung an Figuren ausgebaut.")
        }
        return result
    }

    // MARK: - Tipp

    public static func hints(for game: ChessGame, evaluation: PositionEvaluation, study: Study)
        -> (set: HintSet, isConcrete: Bool, objection: CoachMessage?) {
        let objection = objection(study, in: game)
        var found = hints(for: game, evaluation: study.checked(evaluation))
        let me = game.sideToMove, start = Motif.balance(me, game.placement), course = Course(study.best, in: game, for: me)
        // Wo sonst nur „So stehst du am besten“ stünde, belegt die Variante oft einen kleinen Gewinn.
        if found.set.solution.text.hasSuffix(plainReason), let end = course.settled(above: start), end <= 6,
           let trade = course.trade(upTo: end), trade.value > 0, let won = trade.wonText() {
            let gain = trade.lostText().map { "Unterm Strich bekommst du \(won) für \($0)." } ?? "Damit gewinnst du \(won)."
            found.set.solution.text = found.set.solution.text.dropLast(plainReason.count) + gain
        } else if found.set.solution.text.hasSuffix(plainReason), objection != nil, let best = study.best.first, let kind = game.placement[best.from]?.kind {
            found.set.solution.text = found.set.solution.text.dropLast(plainReason.count) + "Dort ist \(German.pronoun(kind, .nominative)) nur scheinbar in Gefahr."
        }
        return (found.set, found.isConcrete, objection)
    }

    // MARK: - Einwand

    /// Was passiert, wenn der Gegner die Figur schlägt, die der empfohlene Zug anbietet. `nil`, wenn der Zug das nicht aushält.
    static func objection(_ study: Study, in game: ChessGame) -> CoachMessage? {
        guard let answer = study.retaliation, let best = study.best.first,
              WinProbability.percent(for: study.bestScore) - WinProbability.percent(for: answer.score) < 10 else { return nil }
        let me = game.sideToMove, start = Motif.balance(me, game.placement)
        let course = Course([best, answer.move] + answer.line, in: game, for: me), steps = course.steps
        guard steps.count > 2, let offered = steps[1].victim, let first = StepPhrase(steps[2], reader: me) else { return nil }
        let intro = "Schlägt dein Gegner \(German.the(offered, .accusative)) mit \(steps[1].piece == offered ? German.own("sein", offered, .dative) : German.the(steps[1].piece, .dative)), \(first.clause())."
        let annotation = arrow(steps[2].move, .good)
        if steps[2].isMate { return CoachMessage(text: intro, annotation: annotation) }

        var sentences = [intro]
        if case .mate(let count) = answer.score, (1...Motif.longestMate).contains(count) {
            return CoachMessage(text: "\(intro) Das führt in \(count) Zügen zum Matt.", annotation: annotation)
        }
        // Zurückgeholt gilt, was mindestens den Stand vor dem Zug erreicht.
        if let end = course.settled(above: start - 1, from: 2) {
            if let (index, step) = course.prize(upTo: end, from: 2), index > 2, let phrase = StepPhrase(step, reader: me) {
                sentences.append("\(index == 4 ? "Danach" : "Kurz darauf") \(phrase.clause(isLast: true)).")
            }
            if let trade = course.trade(upTo: end), let text = summary(trade) { sentences.append(text) }
        } else {
            // Ohne Gewinn zum Vorzeigen trägt der zweite Zug des Angriffs mehr als die bloße Behauptung, gut zu stehen.
            if steps.count > 4, steps[4].isCheck || Motif.value(steps[4].victim ?? .king) >= 3, let phrase = StepPhrase(steps[4], reader: me) {
                sentences.append("Danach \(phrase.clause(isLast: true)).")
            }
            sentences.append(standing(answer.score))
        }
        return CoachMessage(text: sentences.joined(separator: " "), annotation: annotation)
    }

    static func summary(_ trade: Trade) -> String? {
        switch (trade.wonText(), trade.lostText()) {
        case (let won?, let lost?): trade.value > 0 ? "Unterm Strich bekommst du \(won) für \(lost)." : "Unterm Strich tauschst du \(lost) gegen \(won)."
        case (let won?, nil): "Unterm Strich gewinnst du \(won)."
        case (nil, nil): "Unterm Strich verlierst du nichts."
        case (nil, _?): nil
        }
    }

    static func standing(_ score: Score) -> String {
        switch WinProbability.percent(for: score) {
        case 65...: "Damit stehst du klar besser."
        case 55...: "Damit stehst du etwas besser."
        case 40...: "Damit steht es etwa ausgeglichen."
        default: "Alles andere wäre noch schlechter für dich."
        }
    }
}

extension MoveFacts {
    /// Mit dem, was die Nachrechnung ergeben hat.
    func checked(by study: Study) -> MoveFacts {
        MoveFacts(before: before, move: move, scoreBefore: study.bestScore, scoreAfter: scoreAfter, best: study.best, reply: study.reply, judgement: judgement) ?? self
    }
}
