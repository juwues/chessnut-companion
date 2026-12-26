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
        let draft: Draft = try await single(Prompts.hints, "\(facts.text)\n\nFrage an den Spieler: \(question.text)", schema: Prompts.hintSchema)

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
        facts.addMistake(mistake, revealsBetter: false)
        let draft: Draft = try await single(Prompts.mistake, facts.text, schema: Prompts.textSchema)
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

    private func single<T: Decodable>(_ system: String, _ text: String, schema: JSONValue) async throws -> T {
        for _ in 0..<2 {
            let response = try await api.send(system: system, messages: [Self.user(text)], schema: schema, tools: [])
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

    // MARK: - Rückfragen

    public func answer(_ question: String, about game: ChessGame, player: Side, playerElo: Int,
                       history: [CoachExchange]) async throws -> CoachMessage {
        let facts = try await facts(game, player: player, playerElo: playerElo)
        let past = history.flatMap {
            [Self.user($0.question), JSONValue.object(["role": .string("assistant"), "content": .string($0.answer)])]
        }
        var session = Session(game: game, facts: facts, messages: past + [Self.user("\(facts.text)\n\nRückfrage: \(question)")])
        for exchange in history { session.learn(exchange.answer) }

        var draft: Draft = try await converse(&session)
        var errors = session.errors(in: draft.text)
        if !errors.isEmpty {
            session.messages.append(Self.user(Self.complaint(errors)))
            draft = try await converse(&session)
            errors = session.errors(in: draft.text)
        }
        guard !errors.isEmpty else { return CoachMessage(text: draft.text, annotation: draft.annotation) }
        // Lieber eine kürzere Antwort als eine mit nachweislich falschen Sätzen.
        let kept = CoachText.sentences(draft.text).filter { session.errors(in: $0).isEmpty }.joined(separator: " ")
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
            facts.addMistake(move, revealsBetter: false, tellsEffect: !isClear)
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
        let draft: Draft = try await single(Prompts.report, facts, schema: Prompts.reportSchema)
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

    // MARK: - Gespräch mit Werkzeugschleife

    private struct Session {
        /// Stellung ohne Aufgabe oder Remis durch Vereinbarung, damit Züge prüfbar bleiben.
        let position: ChessGame
        var facts: FactPack
        var messages: [JSONValue]
        var toolCalls = 0
        /// Normalisierte SAN aller Züge aus Partie und Gespräch.
        private var known: Set<String>
        private var claims: Claims

        init(game: ChessGame, facts: FactPack, messages: [JSONValue]) {
            position = ChessGame(fen: game.fen) ?? game
            self.facts = facts
            self.messages = messages
            known = Set(game.moves.map { MoveText.normalize($0.san) })
            claims = Claims(facts.positions, player: facts.player)
        }

        mutating func learn(_ text: String) {
            known.formUnion(MoveText.tokens(in: text).map(MoveText.normalize))
        }

        mutating func check(_ moves: [String], then line: EngineLine?) -> String {
            let count = facts.positions.count
            let text = facts.checked(moves, then: line, from: position)
            for position in facts.positions[count...] { claims.add(position) }
            return text
        }

        func errors(in text: String) -> [String] {
            MoveText.unknownMoves(in: text, known: known, positions: [position]).map { "\($0) ist hier kein möglicher Zug." } + claims.errors(in: text)
        }
    }

    private static let maxToolCalls = 4

    private func converse(_ session: inout Session) async throws -> Draft {
        var schemaRetried = false
        // Höchstens vier Werkzeugrunden, eine Absage und die Antwort, dazu eine Wiederholung.
        for _ in 0..<(Self.maxToolCalls + 3) {
            try Task.checkCancellation()
            let response = try await api.send(system: Prompts.question, messages: session.messages,
                                              schema: Prompts.messageSchema, tools: [Prompts.tool])
            switch response.stopReason {
            case "schema_enforcement_failed":
                if schemaRetried { throw CoachError.unusableAnswer }
                schemaRetried = true
            case "tool_use":
                var results: [JSONValue] = []
                for block in response.content where block["type"]?.string == "tool_use" {
                    results.append(try await run(block, in: &session))
                }
                guard !results.isEmpty else { throw CoachError.unusableAnswer }
                session.messages.append(.object(["role": .string("assistant"), "content": .array(response.content)]))
                session.messages.append(.object(["role": .string("user"), "content": .array(results)]))
            default:
                let draft: Draft = try Self.decode(response)
                session.messages.append(.object(["role": .string("assistant"), "content": .array(response.content)]))
                return draft
            }
        }
        throw CoachError.unusableAnswer
    }

    private func run(_ block: JSONValue, in session: inout Session) async throws -> JSONValue {
        func result(_ content: String, isError: Bool = false) -> JSONValue {
            var object: [String: JSONValue] = [
                "type": .string("tool_result"),
                "tool_use_id": block["id"] ?? .string(""),
                "content": .string(content),
            ]
            if isError { object["is_error"] = .bool(true) }
            return .object(object)
        }

        session.toolCalls += 1
        guard session.toolCalls <= Self.maxToolCalls else {
            return result("Keine weiteren Prüfungen möglich. Antworte jetzt mit dem, was du weißt.", isError: true)
        }
        let moves = block["input"]?["zuege"]?.array?.compactMap(\.string) ?? []
        guard block["name"]?.string == Prompts.toolName, !moves.isEmpty else {
            return result("Ungültiger Aufruf: zuege fehlt.", isError: true)
        }

        var line = session.position
        for text in moves.prefix(12) {
            guard let move = MoveText.move(text, in: line), (try? line.play(move)) != nil else {
                let after = line.moves.isEmpty ? "" : " nach \(line.moves.map(FactPack.plain).joined(separator: ", "))"
                return result("\(text) ist\(after) nicht erlaubt. Möglich: \(Self.alternatives(text, in: line)).", isError: true)
            }
        }
        var best: EngineLine?
        if line.outcome == nil {
            best = try await analyzer.evaluate(EnginePosition(startFEN: session.position.fen, moves: line.uciMoves), limit: limit, multiPV: 1).best
        }
        return result(session.check(line.uciMoves, then: best))
    }

    /// Legale Züge der gemeinten Figurenart; ohne erkennbare Figur alle.
    private static func alternatives(_ text: String, in game: ChessGame) -> String {
        let kind: PieceKind? = if let from = Square(String(text.prefix(2))), text.count >= 4 {
            game.placement[from]?.kind
        } else {
            switch MoveText.normalize(text).first {
            case "K", "O": .king
            case "Q": .queen
            case "R": .rook
            case "B": .bishop
            case "N": .knight
            default: .pawn
            }
        }
        let all = game.legalMoves
        let same = all.filter { game.placement[$0.from]?.kind == kind }
        let moves = (same.isEmpty ? all : same).map(\.uci).sorted()
        return moves.isEmpty ? "kein Zug" : moves.joined(separator: ", ")
    }

    // MARK: - Hilfen

    private func facts(_ game: ChessGame, player: Side, playerElo: Int) async throws -> FactPack {
        try requireKey()
        var facts = FactPack(player: player, playerElo: playerElo)
        facts.addPosition(game)
        var evaluation = PositionEvaluation(lines: [])
        if ChessGame(fen: game.fen)?.legalMoves.isEmpty == false {
            evaluation = try await analyzer.evaluate(EnginePosition(game), limit: limit, multiPV: 3)
        }
        if let last = game.lastMove {
            // Die häufigste Rückfrage gilt dem Zug, der gerade auf dem Brett steht.
            if last.side == player, let mistake = await judged(last, in: game, now: evaluation.best) {
                facts.addMistake(mistake)
            } else {
                facts.addLastMove(last)
            }
        }
        await addThreat(to: &facts, in: game)
        facts.addCandidates(evaluation, in: game)
        return facts
    }

    /// Der eben gespielte Zug im Vergleich zum besten; `nil`, wenn er gut war.
    private func judged(_ last: PlayedMove, in game: ChessGame, now: EngineLine?) async -> MoveFacts? {
        guard let now, let before = ChessGame(fen: last.fenBefore),
              let best = try? await analyzer.evaluate(EnginePosition(startFEN: game.startFEN, moves: game.uciMoves.dropLast()), limit: limit, multiPV: 1).best,
              let facts = MoveFacts(before: before, move: last.move, scoreBefore: best.score, scoreAfter: now.score.negated,
                                    best: best.pv.compactMap(ChessMove.init(uci:)), reply: now.pv.compactMap(ChessMove.init(uci:))),
              facts.judgement != .best, facts.judgement != .good else { return nil }
        return facts
    }

    private static func user(_ text: String) -> JSONValue {
        .object(["role": .string("user"), "content": .string(text)])
    }

    private static func complaint(_ errors: [String]) -> String {
        "Das stimmt nicht: \(errors.joined(separator: " ")) Antworte neu und halte dich an die Fakten."
    }

    private static func annotation(_ arrows: [Draft.Arrow], _ marks: [Draft.Mark]) -> BoardAnnotation {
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

    private struct Draft: Decodable {
        struct Arrow: Decodable { var from, to, tone: String }
        struct Mark: Decodable { var square, tone: String }
        var text: String
        var arrows: [Arrow]
        var marks: [Mark]
        var annotation: BoardAnnotation { ClaudeCoach.annotation(arrows, marks) }
    }
}
