import Analysis
import ChessDomain
import EngineKit
import Foundation

public struct ClaudeCoach: ChessCoach {
    private let api: ClaudeAPI
    private let analyzer: any PositionAnalyzer
    private let limit = SearchLimit(moveTimeMilliseconds: 500)

    public init(apiKey: @escaping @Sendable () -> String?, model: @escaping @Sendable () -> ClaudeModel,
                http: any HTTPClient, analyzer: any PositionAnalyzer) {
        api = ClaudeAPI(apiKey: apiKey, model: model, http: http)
        self.analyzer = analyzer
    }

    // MARK: - Während der Partie

    /// Eine Anfrage für beide Stufen, ohne Werkzeug und ohne Wiederholung. Was nicht brauchbar ist, ersetzt `LocalCoach`.
    public func hints(following question: CoachMessage, for game: ChessGame, evaluation: PositionEvaluation,
                      player: Side, playerElo: Int) async throws -> HintSet {
        struct Draft: Decodable { var idee, loesung: String }
        let facts = FactPack.text(game: game, evaluation: evaluation, player: player, playerElo: playerElo)
        let draft: Draft = try await single(Prompts.hints, "\(facts)\n\nFrage an den Spieler: \(question.text)", schema: Prompts.hintSchema)

        var result = LocalCoach.hints(for: game, evaluation: evaluation).set
        result.question = question
        let position = ChessGame(fen: game.fen) ?? game
        let checker = Checker(position: position, lines: evaluation.lines.map(\.pv))
        let secret = evaluation.best?.pv.first.flatMap(ChessMove.init(uci:))
        // C4: Die Idee darf den Zug nicht verraten.
        if checker.accepts(draft.idee), !(secret.map { MoveText.reveals(draft.idee, move: $0, in: position) } ?? false) {
            result.idea = CoachMessage(text: draft.idee)
        }
        if checker.accepts(draft.loesung) { result.solution.text = draft.loesung }
        return result
    }

    public func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> CoachMessage {
        struct Draft: Decodable { var text: String }
        let reply = mistake.reply.map(\.uci), best = mistake.best.map(\.uci)
        let after = PositionEvaluation(lines: [EngineLine(score: mistake.scoreAfter.negated, pv: reply, depth: 0)])
        let facts = """
        \(FactPack.text(game: mistake.after, evaluation: after, player: mistake.side, playerElo: playerElo))
        Gerade gespielt: \(MoveWording(mistake.move, in: mistake.before)?.text ?? mistake.move.uci)
        Besser wäre gewesen: \(FactPack.german(mistake.before.san(forLine: best).prefix(6)))
        """
        let draft: Draft = try await single(Prompts.mistake, facts, schema: Prompts.textSchema)
        guard Checker(position: mistake.before, lines: [best, [mistake.move.uci] + reply]).accepts(draft.text) else {
            throw CoachError.unusableAnswer
        }
        return CoachMessage(text: draft.text)
    }

    /// Hält Claude an den Fakten: keine Kürzel, und nur Felder, die in Stellung oder Varianten vorkommen.
    private struct Checker {
        private var known: Set<Square>

        init(position: ChessGame, lines: [[String]]) {
            known = Set(position.placement.pieces.map(\.square))
            for move in lines.joined().compactMap(ChessMove.init(uci:)) { known.formUnion([move.from, move.to]) }
        }

        func accepts(_ text: String) -> Bool {
            !text.isEmpty && MoveText.tokens(in: text).isEmpty && MoveText.squares(in: text).isSubset(of: known)
        }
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
        var session = Session(game: game, player: player, facts: facts,
                              messages: past + [Self.user("\(facts)\n\nRückfrage: \(question)")])
        for exchange in history { session.learn(exchange.answer) }

        var draft: Draft = try await converse(&session)
        var unknown = MoveText.unknownMoves(in: draft.text, known: session.known, positions: [session.position])
        if !unknown.isEmpty {
            session.messages.append(Self.user(Self.complaint(unknown)))
            draft = try await converse(&session)
            unknown = MoveText.unknownMoves(in: draft.text, known: session.known, positions: [session.position])
        }
        return CoachMessage(text: draft.text, annotation: unknown.isEmpty ? draft.annotation : .none)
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
            guard let facts = LocalCoach.facts(moment.ply, review, game) else { continue }
            let best = facts.best.map(\.uci), reply = facts.reply.map(\.uci)
            checkers[moment.ply] = Checker(position: facts.before, lines: [best, [facts.move.uci] + reply])
            var block = """
            ply \(moment.ply): \(MoveWording(facts.move, in: facts.before)?.text ?? facts.move.uci) (\(Self.name(facts.judgement))). \(moment.message.text)
            Gewinnchance \(Int(facts.winBefore.rounded())) % -> \(Int(facts.winAfter.rounded())) %. FEN davor: \(facts.before.fen)
            """
            if facts.best.first != facts.move {
                block += "\nNur für dich, nicht verraten: Besser war \(FactPack.german(facts.before.san(forLine: best).prefix(6))). Grund: \(LocalCoach.reason(facts, Voice(isPlayer: true)))"
            }
            if !reply.isEmpty { block += "\nAntwort: \(FactPack.german(facts.after.san(forLine: reply).prefix(6)))" }
            if let likelihood = review.moves[moment.ply].humanLikelihood, facts.judgement != .best {
                block += "\nSpieler dieser Stärke wählen den Zug zu \(Int((likelihood * 100).rounded())) %."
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

        if !draft.fazit.isEmpty, !MoveText.hasNotation(draft.fazit) { report.summary = draft.fazit }
        if !draft.uebung.isEmpty, !MoveText.hasNotation(draft.uebung) { report.training = draft.uebung }
        for index in report.moments.indices {
            let ply = report.moments[index].ply
            guard let item = draft.momente.first(where: { $0.ply == ply }), checkers[ply]?.accepts(item.text) == true else { continue }
            let (text, isCut) = CoachText.withoutBetterMove(item.text, review.moves[ply], in: game)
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
        let player: Side
        var messages: [JSONValue]
        var toolCalls = 0
        /// Normalisierte SAN aller Züge aus Fakten, Partie und Werkzeugergebnissen.
        var known: Set<String> = []

        init(game: ChessGame, player: Side, facts: String, messages: [JSONValue]) {
            position = ChessGame(fen: game.fen) ?? game
            self.player = player
            self.messages = messages
            learn(facts)
            known.formUnion(game.moves.map { MoveText.normalize($0.san) })
        }

        mutating func learn(_ text: String) {
            known.formUnion(MoveText.tokens(in: text).map(MoveText.normalize))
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
        var played: [String] = []
        for text in moves.prefix(12) {
            guard let move = MoveText.move(text, in: line), let step = try? line.play(move) else {
                let after = played.isEmpty ? "" : " nach \(FactPack.german(played))"
                return result("\(text) ist\(after) nicht legal. Möglich: \(Self.alternatives(text, in: line)).",
                              isError: true)
            }
            played.append(step.san)
        }

        var content = "Nach \(FactPack.german(played)): "
        switch line.outcome {
        case .win(let winner, _): content += "Matt, \(FactPack.name(winner)) gewinnt."
        case .draw: content += "Remis."
        case nil:
            let position = EnginePosition(startFEN: session.position.fen, moves: line.uciMoves)
            let evaluation = try await analyzer.evaluate(position, limit: limit, multiPV: 1)
            if let best = evaluation.best {
                content += "Bewertung \(FactPack.describe(best.score, sideToMove: line.sideToMove, player: session.player))"
                content += ", beste Fortsetzung \(FactPack.german(line.san(forLine: best.pv).prefix(8)))"
            } else {
                content += "keine Bewertung."
            }
        }
        session.learn(content)
        return result(content)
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
        let san = (same.isEmpty ? all : same).flatMap { game.san(forLine: [$0.uci]) }.sorted()
        return san.isEmpty ? "kein Zug" : FactPack.german(san)
    }

    // MARK: - Hilfen

    private func facts(_ game: ChessGame, player: Side, playerElo: Int) async throws -> String {
        // Ohne Schlüssel gar nicht erst rechnen.
        guard api.apiKey()?.isEmpty == false else { throw CoachError.missingKey }
        var evaluation = PositionEvaluation(lines: [])
        if ChessGame(fen: game.fen)?.legalMoves.isEmpty == false {
            evaluation = try await analyzer.evaluate(EnginePosition(game), limit: limit, multiPV: 3)
        }
        return FactPack.text(game: game, evaluation: evaluation, player: player, playerElo: playerElo)
    }

    private static func user(_ text: String) -> JSONValue {
        .object(["role": .string("user"), "content": .string(text)])
    }

    private static func complaint(_ moves: [String]) -> String {
        "Diese Züge sind in der Stellung nicht möglich: \(moves.joined(separator: ", ")). Antworte neu und nenne nur "
            + "Züge aus den Fakten oder geprüfte Züge."
    }

    private static func name(_ judgement: MoveJudgement) -> String {
        switch judgement {
        case .best: "bester Zug"
        case .good: "gut"
        case .inaccuracy: "Ungenauigkeit"
        case .mistake: "Fehler"
        case .blunder: "Patzer"
        }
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
