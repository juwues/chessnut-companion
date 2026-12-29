import ChessDomain
import EngineKit
import Foundation

/// Versuch: Das Modell rechnet mit Stockfish nach, bevor es antwortet, und schreibt das ganze Gespräch auf einmal.
/// Noch nicht an die App angeschlossen.
public struct ReckoningCoach: Sendable {
    /// Danach muss das Modell mit dem antworten, was es weiß. Jede Runde kostet den Spieler Wartezeit.
    static let maxRounds = 3
    static let variantsPerRound = 6
    private static let movesPerVariant = 8

    public struct Talk: Sendable {
        /// „Was ist passiert?“, leer bei einem Tipp.
        public var cause: String
        /// „Was wäre besser?“
        public var better: String
        /// „Und wenn er zurückschlägt?“, leer, wenn sich die Frage nicht stellt.
        public var objection: String
        public var ledger: Ledger
    }

    /// Was eine Antwort gekostet hat und wie viel davon das Modell selbst geschrieben hat.
    public struct Ledger: Sendable, Codable {
        public var requests = 0, rounds = 0, variants = 0
        public var isCorrected = false
        /// Was die App widerlegt hat, je Fassung.
        public var complaints: [String] = []
        /// Felder, die am Ende aus `LocalCoach` stammen oder wegfielen.
        public var replaced: [String] = []
        public var inputTokens = 0, outputTokens = 0, cacheReadTokens = 0, cacheWriteTokens = 0
    }

    private let api: ClaudeAPI
    private let analyzer: any PositionAnalyzer
    private let limit = SearchLimit(nodes: 150_000)

    public init(apiKey: @escaping @Sendable () -> String?, http: any HTTPClient, analyzer: any PositionAnalyzer) {
        api = ClaudeAPI(apiKey: apiKey, http: http)
        self.analyzer = analyzer
    }

    public func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> Talk {
        var facts = FactPack(player: mistake.side, playerElo: playerElo)
        facts.addPosition(mistake.before)
        facts.addMistake(mistake)
        let local = LocalCoach.mistake(mistake)
        guard let best = mistake.best.first, best != mistake.move else { throw CoachError.unusableAnswer }
        let desk = Desk(start: mistake.before, best: best, isTip: false, facts: facts, seesMate: [mistake.scoreBefore, mistake.scoreAfter].contains(where: Desk.isMate))
        return try await talk(Prompts.reckonedMistake, desk, fallback: Draft(ursache: local.problem.text, besser: local.better.text, einwand: ""))
    }

    public func tip(for game: ChessGame, evaluation: PositionEvaluation, playerElo: Int) async throws -> Talk {
        // Ohne Vorgeschichte: Varianten beginnen immer in dieser Stellung.
        guard let start = ChessGame(fen: game.fen), let best = evaluation.best?.pv.first.flatMap(ChessMove.init(uci:)) else { throw CoachError.unusableAnswer }
        var facts = FactPack(player: start.sideToMove, playerElo: playerElo)
        facts.addPosition(start)
        if let last = game.lastMove { facts.addLastMove(last) }
        facts.addCandidates(evaluation, in: start)
        let desk = Desk(start: start, best: best, isTip: true, facts: facts, seesMate: evaluation.lines.map(\.score).contains(where: Desk.isMate))
        return try await talk(Prompts.reckonedTip, desk, fallback: Draft(ursache: "", besser: LocalCoach.hints(for: start, evaluation: evaluation).set.solution.text, einwand: ""))
    }

    // MARK: - Gespräch mit dem Modell

    private struct Draft: Decodable { var ursache, besser, einwand: String }

    private func talk(_ system: String, _ desk: Desk, fallback: Draft) async throws -> Talk {
        guard api.hasAccess else { throw CoachError.missingKey }
        var desk = desk, ledger = Ledger()
        var messages: [JSONValue] = [.object(["role": .string("user"), "content": .string(desk.briefing)])]
        while true {
            let mayCalculate = ledger.rounds < Self.maxRounds
            let response = try await ask(system, messages, mayCalculate: mayCalculate, &ledger)
            messages.append(.object(["role": .string("assistant"), "content": .array(response.content)]))
            if response.stopReason == "tool_use", mayCalculate {
                ledger.rounds += 1
                var results: [JSONValue] = []
                for block in response.content where block["type"]?.string == "tool_use" {
                    results.append(await calculate(block, &desk, &ledger))
                }
                messages.append(.object(["role": .string("user"), "content": .array(results)]))
                continue
            }
            guard let text = response.content.last(where: { $0["type"]?.string == "text" })?["text"]?.string,
                  let draft = try? JSONDecoder().decode(Draft.self, from: Data(text.utf8)) else { throw CoachError.unusableAnswer }
            let wrong = desk.errors(in: ["ursache": draft.ursache, "besser": draft.besser, "einwand": draft.einwand])
            ledger.complaints += wrong.sorted { $0.key < $1.key }.flatMap { field, errors in errors.map { "\(field): \($0)" } }
            if !wrong.isEmpty, !ledger.isCorrected {
                ledger.isCorrected = true
                let complaint = wrong.sorted { $0.key < $1.key }.map { "\($0): \($1.joined(separator: " "))" }.joined(separator: "\n")
                messages.append(.object(["role": .string("user"), "content": .string("Das stimmt so nicht:\n\(complaint)\nSchreib alle Felder neu und halte dich an die Fakten.")]))
                continue
            }
            ledger.replaced = wrong.keys.sorted()
            return Talk(cause: desk.isTip ? "" : wrong["ursache"] == nil ? draft.ursache : fallback.ursache,
                        better: wrong["besser"] == nil ? draft.besser : fallback.besser,
                        objection: desk.recapture == nil || wrong["einwand"] != nil ? fallback.einwand : draft.einwand, ledger: ledger)
        }
    }

    private func ask(_ system: String, _ messages: [JSONValue], mayCalculate: Bool, _ ledger: inout Ledger) async throws -> APIResponse {
        for _ in 0..<2 {
            let response = try await api.send(system: system, messages: messages, schema: Prompts.reckonedSchema, extra: [
                "tools": .array([Prompts.reckoningTool]),
                "tool_choice": .object(["type": .string(mayCalculate ? "auto" : "none")]),
                // Jede Runde schickt alles davor noch einmal mit.
                "cache_control": .object(["type": .string("ephemeral")]),
            ])
            ledger.requests += 1
            ledger.inputTokens += response.usage?.input ?? 0
            ledger.outputTokens += response.usage?.output ?? 0
            ledger.cacheReadTokens += response.usage?.cacheRead ?? 0
            ledger.cacheWriteTokens += response.usage?.cacheWrite ?? 0
            switch response.stopReason {
            // Nur diese Absage kann beim zweiten Mal gelingen. Werkzeugaufrufe darin gelten nicht.
            case "schema_enforcement_failed": continue
            case "refusal": throw CoachError.refused
            case "max_tokens": throw CoachError.unusableAnswer
            default: return response
            }
        }
        throw CoachError.unusableAnswer
    }

    // MARK: - Werkzeug

    private func calculate(_ call: JSONValue, _ desk: inout Desk, _ ledger: inout Ledger) async -> JSONValue {
        let variants = (call["input"]?["varianten"]?.array ?? []).map { ($0.array ?? []).compactMap(\.string) }
        var told: [String] = [], isUseful = false
        for variant in variants.prefix(Self.variantsPerRound) {
            let (moves, problem) = desk.read(Array(variant.prefix(Self.movesPerVariant)))
            guard problem == nil else { told.append("\(variant.joined(separator: ", ")): \(problem ?? "")"); continue }
            let position = EnginePosition(startFEN: desk.start.fen, moves: moves.map(\.uci))
            guard let line = await line(position, after: moves, in: desk.start) else { told.append("\(variant.joined(separator: ", ")): Das ließ sich gerade nicht berechnen."); continue }
            told.append(desk.add(moves, line))
            ledger.variants += 1
            isUseful = true
        }
        if variants.count > Self.variantsPerRound { told.append("Mehr als \(Self.variantsPerRound) Varianten auf einmal gehen nicht, der Rest fehlt.") }
        if told.isEmpty { told = ["Es fehlt eine Variante."] }
        return .object(["type": .string("tool_result"), "tool_use_id": call["id"] ?? .null,
                        "content": .string(told.joined(separator: "\n\n")), "is_error": .bool(!isUseful)])
    }

    /// Ist die Partie nach den Zügen zu Ende, hat keine Engine etwas dazu zu sagen.
    private func line(_ position: EnginePosition, after moves: [ChessMove], in start: ChessGame) async -> EngineLine? {
        var game = start
        for move in moves { _ = try? game.play(move) }
        if let outcome = game.outcome { return EngineLine(score: outcome.winner == nil ? .centipawns(0) : .mate(0), pv: [], depth: 0) }
        return try? await analyzer.evaluate(position, limit: limit, multiPV: 1).best
    }
}

/// Eine Stellung, alles, was dazu berechnet ist, und die Prüfung der Antwort dagegen.
private struct Desk {
    let start: ChessGame
    let best: ChessMove
    let isTip: Bool
    /// So schlägt der Gegner die Figur, die der beste Zug scheinbar hergibt. Fehlt, wenn es nach keinem Verlust aussieht.
    let recapture: ChessMove?
    private var facts: FactPack
    private var known: Set<Square>
    private var tried: Set<[ChessMove]> = []
    private var seesMate: Bool

    init(start: ChessGame, best: ChessMove, isTip: Bool, facts: FactPack, seesMate: Bool) {
        self.start = start
        self.best = best
        self.isTip = isTip
        self.facts = facts
        self.seesMate = seesMate
        known = MoveText.squares(in: facts.text)
        recapture = Self.recapture(best, in: start)
    }

    static func isMate(_ score: Score) -> Bool { if case .mate = score { true } else { false } }

    /// Ein Tausch gegen Gleichwertiges oder einen Bauern Unterschied wirft keine Frage auf.
    /// Können mehrere schlagen, fragt ein Spieler nach dem billigsten. Alle zusammen ergäben eine Antwort, der niemand folgen kann.
    private static func recapture(_ best: ChessMove, in start: ChessGame) -> ChessMove? {
        let given = start.placement[best.from].map { Motif.value(best.promotion ?? $0.kind) } ?? 0
        let taken = start.placement[best.to].map { Motif.value($0.kind) } ?? 0
        var next = start
        guard given - taken >= 2, (try? next.play(best)) != nil else { return nil }
        func price(_ move: ChessMove) -> Int {
            // Der König hat keinen Tauschwert, nimmt aber als Letzter.
            guard let piece = next.placement[move.from], piece.kind != .king else { return .max }
            return Motif.value(piece.kind)
        }
        return next.legalMoves.filter { $0.to == best.to }.min { (price($0), $0.uci) < (price($1), $1.uci) }
    }

    var briefing: String {
        guard let recapture else { return facts.text }
        return "\(facts.text)\n\nNaheliegender Einwand: Der Gegner kann die Figur nach dem besten Zug schlagen, das sieht nach Verlust aus. Rechne nach: \(best.uci), \(recapture.uci)"
    }

    /// Die Züge oder, was daran nicht stimmt.
    func read(_ variant: [String]) -> (moves: [ChessMove], problem: String?) {
        var game = start, moves: [ChessMove] = []
        for text in variant {
            guard let move = ChessMove(uci: text.lowercased()) else { return ([], "\(text) ist kein Zug. Schreib Start- und Zielfeld, etwa e2e4.") }
            guard game.isLegal(move) else {
                let others = game.legalMoves.filter { $0.from == move.from }.map(\.uci)
                let hint = others.isEmpty ? "Am Zug \(game.sideToMove == start.sideToMove ? "ist der Spieler" : "ist der Gegner")." : "Von dort geht: \(others.joined(separator: ", "))."
                return ([], "\(text) ist hier nicht erlaubt. \(hint)")
            }
            guard (try? game.play(move)) != nil else { return ([], "\(text) ist hier nicht erlaubt.") }
            moves.append(move)
        }
        return moves.isEmpty ? ([], "Die Variante ist leer.") : (moves, nil)
    }

    mutating func add(_ moves: [ChessMove], _ line: EngineLine) -> String {
        let told = facts.addTrial(moves, then: line, in: start)
        known.formUnion(MoveText.squares(in: told))
        seesMate = seesMate || Self.isMate(line.score)
        tried.insert(Array(moves.prefix(2)))
        return told
    }

    /// Je Feld, was sich widerlegen lässt. Leer, wenn nichts auffällt.
    func errors(in fields: [String: String]) -> [String: [String]] {
        let claims = Claims(facts.positions, player: facts.player)
        var result: [String: [String]] = [:]
        for (field, text) in fields {
            if field == "ursache", isTip { continue }
            if field == "einwand", recapture == nil { continue }
            var errors: [String] = []
            if !CoachText.isComplete(text) {
                errors.append(field == "einwand" ? "Der Einwand steht in den Fakten, beantworte ihn." : "Hier fehlt ein vollständiger Satz.")
            }
            errors += MoveText.tokens(in: text).map { "Statt „\($0)“ schreibst du den Zug in Worten." }
            errors += MoveText.squares(in: text).subtracting(known).map(\.name).sorted().map { "Das Feld \($0) kommt in keiner Rechnung vor." }
            errors += claims.errors(in: text)
            if !seesMate, text.range(of: "(?i)\\bmatt\\b", options: .regularExpression) != nil { errors.append("Ein Matt gibt es hier nicht.") }
            switch field {
            case "ursache" where CoachText.sentences(text).contains { CoachText.givesAway($0, best, in: start) }:
                errors.append("Den besseren Zug nennst du erst in besser.")
            case "besser" where !MoveText.names(best, in: text, of: start):
                errors.append("Der beste Zug ist \(best.uci), nenn ihn mit Figur und Feld.")
            case "einwand" where !tried.contains([best, recapture].compactMap(\.self)):
                errors.append("Rechne zuerst nach, was nach dem Zurückschlagen passiert.")
            default: break
            }
            if !errors.isEmpty { result[field] = errors }
        }
        return result
    }
}
