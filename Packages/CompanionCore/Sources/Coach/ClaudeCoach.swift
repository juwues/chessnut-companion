import Analysis
import ChessDomain
import EngineKit
import Foundation

public struct ClaudeCoach: ChessCoach {
    private let api: ClaudeAPI
    private let analyzer: any PositionAnalyzer
    private let limit = SearchLimit(moveTimeMilliseconds: 500)

    public init(apiKey: @escaping @Sendable () -> String?, http: any HTTPClient,
                analyzer: any PositionAnalyzer) {
        api = ClaudeAPI(apiKey: apiKey, http: http)
        self.analyzer = analyzer
    }

    // MARK: - Während der Partie

    /// Eine Anfrage für beide Stufen, ohne Werkzeug und ohne Wiederholung. Was nicht brauchbar ist, ersetzt `LocalCoach`.
    public func hints(following question: CoachMessage, for game: ChessGame, evaluation: PositionEvaluation,
                      player: Side, playerElo: Int) async throws -> HintSet {
        struct Draft: Decodable { var idee, loesung: String }
        try requireKey()
        guard let secret = evaluation.best?.pv.first.flatMap(ChessMove.init(uci:)) else { throw CoachError.unusableAnswer }
        var facts = FactPack(player: player, playerElo: playerElo)
        facts.addPosition(game)
        if let last = game.lastMove { facts.addLastMove(last) }
        await addThreat(to: &facts, in: game)
        facts.addCandidates(evaluation, in: game)
        let draft: Draft = try await single(Prompts.hints, [Self.message("\(facts.text)\n\nFrage an den Spieler: \(question.text)")], schema: Prompts.hintSchema)

        var result = LocalCoach.hints(for: game, evaluation: evaluation).set
        result.question = question
        let position = ChessGame(fen: game.fen) ?? game
        let checker = Checker(facts)
        // C4: Die Idee darf den Zug nicht verraten, die Lösung muss ihn nennen.
        if checker.accepts(draft.idee), !MoveText.reveals(draft.idee, move: secret, in: position) { result.idea = CoachMessage(text: draft.idee) }
        if checker.accepts(draft.loesung), MoveText.names(secret, in: draft.loesung, of: position) { result.solution.text = draft.loesung }
        return result
    }

    public func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> CoachMessage {
        struct Draft: Decodable { var text: String }
        var facts = FactPack(player: mistake.side, playerElo: playerElo)
        facts.addPosition(mistake.after)
        facts.addMistake(mistake)
        let draft: Draft = try await single(Prompts.mistake, [Self.message(facts.text)], schema: Prompts.textSchema)
        guard Checker(facts).accepts(draft.text) else { throw CoachError.unusableAnswer }
        return CoachMessage(text: draft.text)
    }

    /// Hält Claude an den Fakten: keine Kürzel, nur Felder aus den Fakten und keine Figur, wo keine steht.
    private struct Checker {
        private let known: Set<Square>
        private let claims: Claims

        init(_ facts: FactPack) {
            known = MoveText.squares(in: facts.text)
            claims = Claims(facts.positions, player: facts.player)
        }

        func accepts(_ text: String) -> Bool {
            CoachText.isComplete(text) && MoveText.tokens(in: text).isEmpty && MoveText.squares(in: text).isSubset(of: known) && claims.errors(in: text).isEmpty
        }
    }

    /// Ohne Schlüssel gar nicht erst rechnen.
    private func requireKey() throws {
        guard api.apiKey()?.isEmpty == false else { throw CoachError.missingKey }
    }

    /// Die Engine zieht für den Gegner, als hätte der Spieler ausgesetzt. Fehlt das Ergebnis, fehlt nur diese eine Zeile.
    private func addThreat(to facts: inout FactPack, in game: ChessGame) async {
        guard game.sideToMove == facts.player, !game.isOver, let flipped = FactPack.flipped(game), !flipped.isOver else { return }
        let evaluation = try? await analyzer.evaluate(EnginePosition(startFEN: flipped.fen), limit: limit, multiPV: 1)
        facts.addThreat(evaluation?.best, in: flipped)
    }

    private func single<T: Decodable>(_ system: String, _ messages: [JSONValue], schema: JSONValue) async throws -> T {
        for _ in 0..<2 {
            let response = try await api.send(system: system, messages: messages, schema: schema)
            // Nur diese Absage kann beim zweiten Mal gelingen.
            if response.stopReason != "schema_enforcement_failed" { return try Self.decode(response) }
        }
        throw CoachError.unusableAnswer
    }

    private static func decode<T: Decodable>(_ response: APIResponse) throws -> T {
        if response.stopReason == "refusal" { throw CoachError.refused }
        guard response.stopReason != "max_tokens",
              let text = response.content.last(where: { $0["type"]?.string == "text" })?["text"]?.string,
              let value = try? JSONDecoder().decode(T.self, from: Data(text.utf8)) else { throw CoachError.unusableAnswer }
        return value
    }

    // MARK: - Fragen zur Auswertung

    public func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame,
                       player: Side, playerElo: Int) async throws -> CoachMessage {
        try requireKey()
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

        let system = Prompts.answer(to: question)
        var draft: AnswerDraft = try await single(system, [Self.message(facts.text)], schema: Prompts.messageSchema)
        let wrong = errors(draft.text)
        if !wrong.isEmpty {
            let complaint = "Das stimmt so nicht: \(wrong.joined(separator: " ")) Antworte neu und halte dich an die Fakten."
            draft = try await single(system, [Self.message(facts.text), Self.message(draft.text, role: "assistant"), Self.message(complaint)],
                                     schema: Prompts.messageSchema)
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

    /// Die Befunde stehen durch `LocalCoach` fest, Claude formuliert sie in einer Anfrage aus.
    public func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport {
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
        let draft: Draft = try await single(Prompts.report, [Self.message(facts)], schema: Prompts.reportSchema)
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

    private static func message(_ text: String, role: String = "user") -> JSONValue {
        .object(["role": .string(role), "content": .string(text)])
    }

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
        var annotation: BoardAnnotation { ClaudeCoach.annotation(arrows, marks) }
    }
}
