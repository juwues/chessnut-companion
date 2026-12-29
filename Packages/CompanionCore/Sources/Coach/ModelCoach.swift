import Analysis
import ChessDomain
import EngineKit
import Foundation

/// Der Coach mit Sprachmodell, gleich über welchen Zugang: Er stellt die Fakten zusammen und rechnet die Antworten nach.
struct ModelCoach: ChessCoach, CoachBriefer {
    let model: any LanguageModel
    let analyzer: any PositionAnalyzer
    private let limit = SearchLimit(moveTimeMilliseconds: 500)

    // MARK: - Während der Partie

    /// Eine Anfrage für beide Stufen, ohne Werkzeug und ohne Wiederholung. Was nicht brauchbar ist, ersetzt `LocalCoach`.
    func hints(following question: CoachMessage, for game: ChessGame, evaluation: PositionEvaluation,
               player: Side, playerElo: Int) async throws -> HintSet {
        struct Draft: Decodable { var idee, loesung: String }
        try requireAccess()
        guard let secret = evaluation.best?.pv.first.flatMap(ChessMove.init(uci:)) else { throw CoachError.unusableAnswer }
        var facts = FactPack(player: player, playerElo: playerElo)
        facts.addPosition(game)
        if let last = game.lastMove { facts.addLastMove(last) }
        await addThreat(to: &facts, in: game)
        facts.addCandidates(evaluation, in: game)
        let draft: Draft = try await ask(.hints, "\(facts.text)\n\nFrage an den Spieler: \(question.text)")

        var result = LocalCoach.hints(for: game, evaluation: evaluation).set
        result.question = question
        let position = ChessGame(fen: game.fen) ?? game
        let checker = Checker(facts)
        // C4: Die Idee darf den Zug nicht verraten, die Lösung muss ihn nennen.
        if checker.accepts(draft.idee), !MoveText.reveals(draft.idee, move: secret, in: position) { result.idea = CoachMessage(text: draft.idee) }
        if checker.accepts(draft.loesung), MoveText.names(secret, in: draft.loesung, of: position) { result.solution.text = draft.loesung }
        return result
    }

    func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> CoachMessage {
        struct Draft: Decodable { var text: String }
        var facts = FactPack(player: mistake.side, playerElo: playerElo)
        facts.addPosition(mistake.after)
        facts.addMistake(mistake)
        let draft: Draft = try await ask(.mistake, facts.text)
        guard Checker(facts).accepts(draft.text) else { throw CoachError.unusableAnswer }
        return CoachMessage(text: draft.text)
    }

    // MARK: - Ganzes Gespräch

    func briefing(on mistake: MoveFacts, playerElo: Int) async throws -> CoachBriefing {
        struct Draft: Decodable { var ursache, besser, einwand: String }
        try requireAccess()
        var result = CoachBriefing(mistake)
        guard let best = mistake.best.first, best != mistake.move else { return result }
        var facts = FactPack(player: mistake.side, playerElo: playerElo)
        facts.addPosition(mistake.after)
        facts.addMistake(mistake, keepsSecret: false)
        let objection = await Objection.find(against: best, worth: mistake.scoreBefore, in: mistake.before, analyzer, GameReviewer.defaultLimit)
        if let objection { facts.addObjection(objection) }
        let draft: Draft = try await ask(.mistakeTalk, facts.text)

        let checker = Checker(facts)
        var rejected = checker.errors(in: draft.ursache)
        if CoachText.sentences(draft.ursache).contains(where: { CoachText.givesAway($0, best, in: mistake.before) }) { rejected.append("Die Ursache verrät den besseren Zug.") }
        if rejected.isEmpty { result.problem?.text = draft.ursache }
        result.rejected += rejected
        result.accept(draft.besser, naming: best, in: mistake.before, checker.errors(in: draft.besser))
        if let objection { result.answer(objection, draft.einwand, checker.errors(in: draft.einwand)) }
        return result
    }

    func briefing(for game: ChessGame, evaluation: PositionEvaluation, playerElo: Int) async throws -> CoachBriefing {
        struct Draft: Decodable { var idee, loesung, einwand: String }
        try requireAccess()
        guard let line = evaluation.best, let best = line.pv.first.flatMap(ChessMove.init(uci:)), let position = ChessGame(fen: game.fen) else { throw CoachError.unusableAnswer }
        var result = CoachBriefing(for: game, evaluation: evaluation)
        var facts = FactPack(player: game.sideToMove, playerElo: playerElo)
        facts.addPosition(game)
        if let last = game.lastMove { facts.addLastMove(last) }
        // Gleichzeitig gerechnet, beides hält die Anfrage auf.
        async let found = Objection.find(against: best, worth: line.score, in: position, analyzer, GameReviewer.defaultLimit)
        await addThreat(to: &facts, in: game)
        facts.addCandidates(evaluation, in: game)
        let objection = await found
        if let objection { facts.addObjection(objection) }
        let question = LocalCoach.hints(for: game, evaluation: evaluation).set.question.text
        let draft: Draft = try await ask(.hintTalk, "\(facts.text)\n\nFrage an den Spieler: \(question)")

        let checker = Checker(facts)
        var rejected = checker.errors(in: draft.idee)
        if MoveText.reveals(draft.idee, move: best, in: position) { rejected.append("Die Idee verrät den Zug.") }
        if rejected.isEmpty { result.idea = CoachMessage(text: draft.idee) }
        result.rejected += rejected
        result.accept(draft.loesung, naming: best, in: position, checker.errors(in: draft.loesung))
        if let objection { result.answer(objection, draft.einwand, checker.errors(in: draft.einwand)) }
        return result
    }

    /// Hält das Modell an den Fakten: keine Kürzel, nur Felder aus den Fakten und keine Figur, wo keine steht.
    private struct Checker {
        private let known: Set<Square>
        private let facts: FactPack

        init(_ facts: FactPack) {
            known = MoveText.squares(in: facts.text)
            self.facts = facts
        }

        func accepts(_ text: String) -> Bool { errors(in: text).isEmpty }

        func errors(in text: String) -> [String] {
            guard CoachText.isComplete(text) else { return ["Der Text ist leer oder bricht ab."] }
            return MoveText.tokens(in: text).map { "Kürzel „\($0)“." }
                + MoveText.squares(in: text).subtracting(known).map(\.name).sorted().map { "Das Feld \($0) kommt in den Fakten nicht vor." }
                + facts.errors(in: text)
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

private extension CoachBriefing {
    mutating func accept(_ text: String, naming move: ChessMove, in game: ChessGame, _ errors: [String]) {
        let errors = errors + (MoveText.names(move, in: text, of: game) ? [] : ["Der bessere Zug fehlt."])
        if errors.isEmpty { better.text = text }
        rejected += errors
    }

    mutating func answer(_ found: Objection, _ text: String, _ errors: [String]) {
        rejected += errors
        guard errors.isEmpty, let capture = found.position.lastMove?.move, let next = found.line.pv.first.flatMap(ChessMove.init(uci:)) else { return }
        objection = CoachMessage(text: text, annotation: BoardAnnotation(arrows: [
            .init(from: capture.from, to: capture.to, tone: .bad), .init(from: next.from, to: next.to, tone: .good),
        ]))
    }
}
