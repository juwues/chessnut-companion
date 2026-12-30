import Analysis
import ChessDomain
import EngineKit
import Foundation

/// Der Coach mit Sprachmodell, gleich über welchen Zugang: Er stellt die Fakten zusammen und rechnet die Antworten nach.
struct ModelCoach: ChessCoach, ConversationWriter {
    let model: any LanguageModel
    let analyzer: any PositionAnalyzer
    private let limit = SearchLimit(moveTimeMilliseconds: 500)

    // MARK: - Während der Partie

    /// Eine Anfrage für alle Fragen, die der Spieler stellen kann, ohne Werkzeug und ohne Wiederholung.
    func script(for situation: TalkSituation, from local: ConversationScript, playerElo: Int) async throws -> ConversationScript {
        let mistake = situation.facts, isVague = !situation.talk.isConcrete
        let questions = TalkQuestion.allCases.filter { situation.allows($0) && local.answers[$0] != nil }
        guard isVague || !questions.isEmpty else { return local }
        try requireAccess()
        var facts = FactPack(player: mistake.side, playerElo: playerElo)
        facts.addPosition(mistake.after)
        facts.addMistake(mistake, keepsSecret: false)
        facts.addAnswers(situation.study, hasObjection: questions.contains(.objection), in: mistake.before)
        facts.add("\nSchon gelesen: \(Self.flat(local.problem.message.text))\n\nGefragt:")
        if isVague { facts.addRequest("ursache", "„Was genau war an meinem Zug schwach?“", proven: nil) }
        for question in questions {
            let last: TalkQuestion? = switch question {
            case .refutation, .better: nil
            case .objection: .better
            case .continuation: questions.contains(.objection) ? .objection : .better
            }
            facts.addRequest(question.field, "„\(situation.text(of: question, after: last))“", proven: local.answers[question]?.message.text)
        }
        let draft: [String: String] = try await ask(.mistake, facts.text), checker = Checker(facts, line: facts.line)
        func isUsable(_ text: String, for question: TalkQuestion?) -> Bool {
            guard checker.accepts(text), let best = mistake.best.first else { return false }
            return switch question {
            case .better: MoveText.names(best, in: text, of: mistake.before)
            // Danach kann der Spieler noch fragen, was besser wäre.
            case nil, .refutation: !CoachText.allSentences(text).contains { CoachText.givesAway($0, best, in: mistake.before) }
            case .objection, .continuation: true
            }
        }

        var result = local
        if isVague, let text = draft["ursache"], isUsable(text, for: nil) { result.explanation = CoachMessage(text: text) }
        // Nur der Text: Zeichnung und Stellung kommen aus der Variante.
        for question in questions { if let text = draft[question.field], isUsable(text, for: question) { result.answers[question]?.message.text = text } }
        return result
    }

    func hints(for game: ChessGame, evaluation: PositionEvaluation, study: Study?, from local: HintScript, playerElo: Int) async throws -> HintScript {
        try requireAccess()
        guard let position = ChessGame(fen: game.fen), let best = evaluation.best?.pv.first.flatMap(ChessMove.init(uci:)) else { return local }
        var facts = FactPack(player: game.sideToMove, playerElo: playerElo)
        facts.addPosition(game)
        if let last = game.lastMove { facts.addLastMove(last) }
        await addThreat(to: &facts, in: game)
        facts.addCandidates(evaluation, in: game)
        if let study { facts.addAnswers(study, hasObjection: local.objection != nil, in: position) }
        facts.add("\nSchon gelesen: \(Self.flat(local.set.question.text))\n\nGefragt:")
        facts.addRequest("idee", "„Gib mir einen Tipp.“", proven: local.set.idea.text)
        facts.addRequest("loesung", "„Zeig mir den Zug.“", proven: local.set.solution.text)
        if let objection = local.objection { facts.addRequest("einwand", "„\(TalkQuestion.objection(to: best, in: position))“", proven: objection.text) }
        let draft: [String: String] = try await ask(.hints, facts.text), checker = Checker(facts, line: facts.line)

        var result = local
        // C4: Die Idee darf den Zug nicht verraten, die Lösung muss ihn nennen. Die Zeichnung zur lokalen Idee passt nicht zu einer anderen.
        if let text = draft["idee"], checker.accepts(text), !MoveText.reveals(text, move: best, in: position) { result.set.idea = CoachMessage(text: text) }
        if let text = draft["loesung"], checker.accepts(text), MoveText.names(best, in: text, of: position) { result.set.solution.text = text }
        if let text = draft["einwand"], checker.accepts(text) { result.objection?.text = text }
        return result
    }

    private static func flat(_ text: String) -> String { CoachText.paragraphs(text).joined(separator: " ") }

    /// Hält das Modell an den Fakten: keine Kürzel, nur Felder aus den Fakten und keine Figur, wo keine steht.
    private struct Checker {
        private let known: Set<Square>
        private let claims: Claims

        init(_ facts: FactPack, line: Claims.Line? = nil) {
            known = MoveText.squares(in: facts.text)
            claims = Claims(facts.positions, player: facts.player, line: line)
        }

        func accepts(_ text: String) -> Bool {
            CoachText.isComplete(text) && MoveText.tokens(in: text).isEmpty && MoveText.squares(in: text).isSubset(of: known) && claims.errors(in: text).isEmpty
        }
    }

    /// Ohne Zugang gar nicht erst rechnen.
    private func requireAccess() throws {
        guard model.hasAccess else { throw CoachError.missingKey }
    }

    /// Die Engine zieht für den Gegner, als hätte der Spieler ausgesetzt. Fehlt das Ergebnis, fehlt nur diese eine Zeile.
    private func addThreat(to facts: inout FactPack, in game: ChessGame) async {
        guard game.sideToMove == facts.player, !game.isOver, let flipped = FactPack.flipped(game), !flipped.isOver else { return }
        let evaluation = try? await analyzer.evaluate(EnginePosition(startFEN: flipped.fen), limit: limit, multiPV: 1)
        facts.addThreat(evaluation?.best, in: flipped)
    }

    private func ask<T: Decodable>(_ task: CoachTask, _ facts: String, correcting: Correction? = nil) async throws -> T {
        let answer = try await model.answer(task, facts: facts, correcting: correcting)
        guard let value = try? JSONDecoder().decode(T.self, from: answer) else { throw CoachError.unusableAnswer }
        return value
    }

    // MARK: - Fragen zur Auswertung

    func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame,
                player: Side, playerElo: Int) async throws -> CoachMessage {
        try requireAccess()
        guard let move = LocalCoach.facts(ply, review, game),
              let position = try? ChessGame(startFEN: game.startFEN, moves: game.moves.prefix(ply + 1).map(\.move)) else { throw CoachError.unusableAnswer }
        var facts = FactPack(player: player, playerElo: playerElo)
        if question == .warningSign {
            // Zu erkennen war der Fehler vor dem Zug.
            facts.addPosition(move.before)
            facts.addMistake(move)
        } else {
            facts.addPosition(position)
            if let last = position.lastMove { facts.addLastMove(last) }
            await addThreat(to: &facts, in: position)
            facts.addCandidates(try await analyzer.evaluate(EnginePosition(position), limit: limit, multiPV: 3), in: position, after: position.lastMove)
        }

        let claims = Claims(facts.positions, player: player)
        func errors(_ text: String) -> [String] {
            var errors = MoveText.tokens(in: text).map { "Statt „\($0)“ schreibst du den Zug in Worten." } + claims.errors(in: text)
            // Danach fragt der Spieler eigens, die Antwort darauf soll nicht hier stehen.
            if question == .warningSign, let best = move.best.first, CoachText.sentences(text).contains(where: { CoachText.givesAway($0, best, in: move.before) }) {
                errors.append("Den besseren Zug nennst du nicht.")
            }
            return errors
        }

        var draft: AnswerDraft = try await ask(.question(question), facts.text)
        let wrong = errors(draft.text)
        if !wrong.isEmpty {
            let complaint = "Das stimmt so nicht: \(wrong.joined(separator: " ")) Antworte neu und halte dich an die Fakten."
            draft = try await ask(.question(question), facts.text, correcting: Correction(draft: draft.text, complaint: complaint))
        }
        guard CoachText.isComplete(draft.text) else { throw CoachError.unusableAnswer }
        if errors(draft.text).isEmpty {
            // Auf dem Brett steht die Lage nach dem Zug, die Antwort handelt von der davor.
            return CoachMessage(text: draft.text, annotation: question == .warningSign ? .none : draft.annotation)
        }
        // Lieber eine kürzere Antwort als eine mit nachweislich falschen Sätzen.
        let kept = CoachText.sentences(draft.text).filter { errors($0).isEmpty }.joined(separator: " ")
        guard !kept.isEmpty else { throw CoachError.unusableAnswer }
        return CoachMessage(text: kept)
    }

    // MARK: - Auswertung

    /// Die Befunde stehen durch `LocalCoach` fest, das Modell formuliert sie in einer Anfrage aus.
    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport {
        struct Draft: Decodable {
            struct Moment: Decodable { var ply: Int; var titel, text: String }
            var fazit, uebung: String
            var momente: [Moment]
        }
        var report = LocalCoach.report(for: game, review: review, player: player)
        var checkers: [Int: Checker] = [:]
        var blocks: [String] = []
        for moment in report.moments {
            guard let move = LocalCoach.facts(moment.ply, review, game) else { continue }
            var facts = FactPack(player: player, playerElo: playerElo)
            facts.addPosition(move.before)
            // Ist der Befund eindeutig, lenken Nebenwirkungen des Zugs nur davon ab.
            let isClear = !moment.title.isEmpty
            facts.add("Befund: \([moment.title, moment.message.text].filter { !$0.isEmpty }.joined(separator: ". "))")
            facts.addMistake(move, tellsEffect: !isClear)
            checkers[moment.ply] = Checker(facts)
            // Spieler und Stärke stehen schon über allen Lernmomenten.
            var block = "ply \(moment.ply)\n" + facts.text.split(separator: "\n").dropFirst().joined(separator: "\n")
            if let likelihood = review.moves[moment.ply].humanLikelihood, move.judgement != .best {
                block += "\n- Spieler dieser Stärke wählen den Zug zu \(Int((likelihood * 100).rounded())) %."
            }
            blocks.append(block)
        }
        let own = review.stats(for: player), other = review.stats(for: player.opposite)
        let facts = """
        Spieler: \(FactPack.name(player)), Stärke etwa \(playerElo). Ergebnis: \(game.outcome?.pgnResult ?? "offen"), \(game.moves.count / 2) Züge
        Genauigkeit \(Int(own.accuracy.rounded())) %, Gegner \(Int(other.accuracy.rounded())) %. Fehler \(own.errors), Gegner \(other.errors)
        Verlauf: \(report.summary)

        Lernmomente:
        \(blocks.isEmpty ? "keine" : blocks.joined(separator: "\n\n"))
        """
        let draft: Draft = try await ask(.report, facts)
        // Eine leere Besprechung würde sonst als fertig gespeichert und nie wieder angefragt.
        guard report.moments.isEmpty || !draft.momente.isEmpty else { throw CoachError.unusableAnswer }

        if CoachText.isComplete(draft.fazit), !MoveText.hasNotation(draft.fazit) { report.summary = draft.fazit }
        if CoachText.isComplete(draft.uebung), !MoveText.hasNotation(draft.uebung) { report.training = draft.uebung }
        for index in report.moments.indices {
            let ply = report.moments[index].ply
            guard let item = draft.momente.first(where: { $0.ply == ply }), checkers[ply]?.accepts(item.text) == true else { continue }
            let (text, isCut) = CoachText.withoutBetterMove(CoachText.withoutTitle(item.text, item.titel), review.moves[ply], in: game)
            guard !text.isEmpty else { continue }
            report.moments[index].message.text = text
            if !isCut, !item.titel.isEmpty, !MoveText.hasNotation(item.titel) { report.moments[index].title = item.titel }
        }
        return report
    }

    // MARK: - Hilfen

    private static func annotation(_ arrows: [AnswerDraft.Arrow], _ marks: [AnswerDraft.Mark]) -> BoardAnnotation {
        var result = BoardAnnotation()
        for item in arrows {
            guard let from = Square(item.from), let to = Square(item.to), from != to, result.arrows.count < 4,
                  !result.arrows.contains(where: { $0.from == from && $0.to == to }) else { continue }
            result.arrows.append(.init(from: from, to: to, tone: .init(rawValue: item.tone) ?? .neutral))
        }
        for item in marks {
            guard let square = Square(item.square), result.marks.count < 6,
                  !result.marks.contains(where: { $0.square == square }) else { continue }
            result.marks.append(.init(square: square, tone: .init(rawValue: item.tone) ?? .neutral))
        }
        return result
    }

    private struct AnswerDraft: Decodable {
        struct Arrow: Decodable { var from, to, tone: String }
        struct Mark: Decodable { var square, tone: String }
        var text: String
        var arrows: [Arrow]
        var marks: [Mark]
        var annotation: BoardAnnotation { ModelCoach.annotation(arrows, marks) }
    }
}

private extension TalkQuestion {
    /// Feld in der Antwort des Modells.
    var field: String {
        switch self {
        case .refutation: "weg"
        case .better: "besser"
        case .objection: "einwand"
        case .continuation: "weiter"
        }
    }
}
