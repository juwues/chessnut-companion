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

    // MARK: - Tipps und Rückfragen

    public func hint(for game: ChessGame, player: Side, playerElo: Int, level: HintLevel) async throws -> CoachMessage {
        let (evaluation, facts) = try await facts(game, player: player, playerElo: playerElo)
        let kind = switch level {
        case .question: "Frage"
        case .idea: "Idee"
        case .solution: "Lösung"
        }
        // C4 gilt nur, solange der Zug geheim bleiben soll.
        let secret = level == .solution ? nil : evaluation.best?.pv.first.flatMap(ChessMove.init(uci:))
        var session = Session(game: game, player: player, facts: facts,
                              messages: [Self.user("\(facts)\n\nGib den Tipp „\(kind)“.")])
        let position = session.position

        func problems(_ draft: Draft) -> (text: [String], revealsText: Bool, revealsArrow: Bool) {
            let unknown = MoveText.unknownMoves(in: draft.text, known: session.known, positions: [position])
            guard let secret else { return (unknown, false, false) }
            return (unknown, MoveText.reveals(draft.text, move: secret, in: position),
                    draft.annotation.arrows.contains { $0.from == secret.from && $0.to == secret.to })
        }

        var draft: Draft = try await structured(&session, effort: "low", schema: Prompts.messageSchema)
        var found = problems(draft)
        if !found.text.isEmpty || found.revealsText || found.revealsArrow {
            var complaints: [String] = []
            if found.revealsText || found.revealsArrow {
                complaints.append("Dein Tipp verrät den besten Zug. Nenne ihn nicht und zeichne keinen Pfeil dafür.")
            }
            if !found.text.isEmpty { complaints.append(Self.complaint(found.text)) }
            session.messages.append(Self.user(complaints.joined(separator: " ")))
            draft = try await structured(&session, effort: "low", schema: Prompts.messageSchema)
            found = problems(draft)
        }

        if found.revealsText { return CoachMessage(text: Self.neutralQuestion(position, player: player)) }
        var annotation = draft.annotation
        if let secret {
            annotation.arrows.removeAll { $0.from == secret.from && $0.to == secret.to }
            // Start- und Zielfeld zusammen markiert verrät den Zug ebenso.
            if annotation.marks.contains(where: { $0.square == secret.from }) {
                annotation.marks.removeAll { $0.square == secret.to }
            }
        }
        return CoachMessage(text: draft.text, annotation: found.text.isEmpty ? annotation : .none)
    }

    public func answer(_ question: String, about game: ChessGame, player: Side, playerElo: Int,
                       history: [CoachExchange]) async throws -> CoachMessage {
        let (_, facts) = try await facts(game, player: player, playerElo: playerElo)
        let past = history.flatMap {
            [Self.user($0.question), JSONValue.object(["role": .string("assistant"), "content": .string($0.answer)])]
        }
        var session = Session(game: game, player: player, facts: facts,
                              messages: past + [Self.user("\(facts)\n\nRückfrage: \(question)")])
        for exchange in history { session.learn(exchange.answer) }

        var draft: Draft = try await structured(&session, effort: "low", schema: Prompts.messageSchema)
        var unknown = MoveText.unknownMoves(in: draft.text, known: session.known, positions: [session.position])
        if !unknown.isEmpty {
            session.messages.append(Self.user(Self.complaint(unknown)))
            draft = try await structured(&session, effort: "low", schema: Prompts.messageSchema)
            unknown = MoveText.unknownMoves(in: draft.text, known: session.known, positions: [session.position])
        }
        return CoachMessage(text: draft.text, annotation: unknown.isEmpty ? draft.annotation : .none)
    }

    // MARK: - Auswertung

    public func report(for game: ChessGame, review: GameReview, player: Side,
                       playerElo: Int) async throws -> CoachReport {
        var offered = review.criticalMoments(for: player)
        if offered.count < 3 {
            // Mit den größten kleinen Verlusten auffüllen; eine fehlerfreie Partie bleibt ohne Momente.
            let extra = review.moves
                .filter { $0.side == player && $0.judgement == .good && $0.winBefore >= 5 && $0.winLoss >= 2 }
                .sorted { $0.winLoss > $1.winLoss }
                .prefix(3 - offered.count)
            offered = (offered + extra).sorted { $0.ply < $1.ply }
        }

        // Stellungen vor und nach jedem angebotenen Zug.
        var positions: [Int: [ChessGame]] = [:]
        var blocks: [String] = []
        var known = Set(game.moves.map { MoveText.normalize($0.san) })
        for moment in offered {
            guard let before = ChessGame(fen: game.fen(atPly: moment.ply)),
                  let after = ChessGame(fen: game.fen(atPly: moment.ply + 1)) else { continue }
            positions[moment.ply] = [before, after]
            known.formUnion(moment.bestLine.map(MoveText.normalize))
            var block = """
            ply \(moment.ply): \(moment.ply / 2 + 1). Zug, gespielt \(GermanNotation.display(moment.san)) \
            (\(Self.name(moment.judgement)), Gewinnchance \(Int(moment.winBefore.rounded())) % -> \
            \(Int(moment.winAfter.rounded())) %)
            Besser: \(FactPack.german(moment.bestLine.prefix(8)))
            FEN davor: \(before.fen)
            """
            let hanging = Attacks.hanging(player, in: after.placement).map(\.name)
            if !hanging.isEmpty { block += "\nDanach ungedeckt und angegriffen: \(hanging.joined(separator: ", "))" }
            if let likelihood = moment.humanLikelihood {
                block += "\nSpieler dieser Stärke wählen den Zug zu \(Int((likelihood * 100).rounded())) %."
            }
            blocks.append(block)
        }

        let accuracy = player == .white ? review.accuracyWhite : review.accuracyBlack
        let facts = """
        Spieler: \(FactPack.name(player)), Stärke etwa \(playerElo)
        Ergebnis: \(game.outcome?.pgnResult ?? "offen")
        Genauigkeit: \(Int(accuracy.rounded())) %. Ungenauigkeiten \(review.count(.inaccuracy, for: player)), \
        Fehler \(review.count(.mistake, for: player)), Patzer \(review.count(.blunder, for: player))
        Partie: \(FactPack.german(game.moves.map(\.san)))

        Angebotene Lernmomente:
        \(blocks.isEmpty ? "keine" : blocks.joined(separator: "\n\n"))
        """
        var session = Session(game: game, player: player, facts: facts, tools: [],
                              messages: [Self.user("\(facts)\n\nErstelle die Auswertung.")])
        session.known.formUnion(known)

        func check(_ draft: ReportDraft) -> (complaint: String?, report: CoachReport) {
            var moments: [CoachMoment] = []
            var wrongPly = false
            var unknown: [String] = []
            for item in draft.moments {
                guard let boards = positions[item.ply], !moments.contains(where: { $0.ply == item.ply }) else {
                    wrongPly = true
                    continue
                }
                let found = MoveText.unknownMoves(in: item.text, known: session.known, positions: boards)
                unknown += found
                let annotation = Self.annotation(item.arrows, item.marks)
                moments.append(CoachMoment(ply: item.ply, title: item.title, message: CoachMessage(
                    text: item.text, annotation: found.isEmpty ? annotation : .none)))
            }
            let general = MoveText.unknownMoves(in: draft.summary + " " + draft.training, known: session.known,
                                                positions: positions.values.flatMap { $0 })
            unknown += general
            var complaints: [String] = []
            if wrongPly { complaints.append("Verwende jeden angebotenen ply höchstens einmal und keinen anderen.") }
            if !unknown.isEmpty { complaints.append(Self.complaint(unknown)) }
            return (complaints.isEmpty ? nil : complaints.joined(separator: " "),
                    CoachReport(summary: draft.summary, moments: moments.sorted { $0.ply < $1.ply },
                                training: draft.training))
        }

        var draft: ReportDraft = try await structured(&session, effort: "medium", schema: Prompts.reportSchema)
        var result = check(draft)
        if let complaint = result.complaint {
            session.messages.append(Self.user(complaint))
            draft = try await structured(&session, effort: "medium", schema: Prompts.reportSchema)
            result = check(draft)
        }
        return result.report
    }

    // MARK: - Gespräch mit Werkzeugschleife

    private struct Session {
        /// Stellung ohne Aufgabe oder Remis durch Vereinbarung, damit Züge prüfbar bleiben.
        let position: ChessGame
        let player: Side
        var tools: [JSONValue]
        var messages: [JSONValue]
        var toolCalls = 0
        /// Normalisierte SAN aller Züge aus Fakten, Partie und Werkzeugergebnissen.
        var known: Set<String> = []

        init(game: ChessGame, player: Side, facts: String, tools: [JSONValue] = [Prompts.tool],
             messages: [JSONValue]) {
            position = ChessGame(fen: game.fen) ?? game
            self.player = player
            self.tools = tools
            self.messages = messages
            learn(facts)
            known.formUnion(game.moves.map { MoveText.normalize($0.san) })
        }

        mutating func learn(_ text: String) {
            known.formUnion(MoveText.tokens(in: text).map(MoveText.normalize))
        }
    }

    private static let maxToolCalls = 4

    private func structured<T: Decodable>(_ session: inout Session, effort: String, schema: JSONValue) async throws -> T {
        var schemaRetried = false
        // Höchstens vier Werkzeugrunden, eine Absage und die Antwort, dazu eine Wiederholung.
        for _ in 0..<(Self.maxToolCalls + 3) {
            try Task.checkCancellation()
            let response = try await api.send(messages: session.messages, effort: effort, schema: schema,
                                              tools: session.tools)
            switch response.stopReason {
            case "refusal": throw CoachError.refused
            case "max_tokens": throw CoachError.unusableAnswer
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
                let text = response.content.last { $0["type"]?.string == "text" }?["text"]?.string
                guard let text, let value = try? JSONDecoder().decode(T.self, from: Data(text.utf8)) else {
                    throw CoachError.unusableAnswer
                }
                session.messages.append(.object(["role": .string("assistant"), "content": .array(response.content)]))
                return value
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

    private func facts(_ game: ChessGame, player: Side, playerElo: Int) async throws -> (PositionEvaluation, String) {
        // Ohne Schlüssel gar nicht erst rechnen.
        guard api.apiKey()?.isEmpty == false else { throw CoachError.missingKey }
        var evaluation = PositionEvaluation(lines: [])
        if ChessGame(fen: game.fen)?.legalMoves.isEmpty == false {
            evaluation = try await analyzer.evaluate(EnginePosition(game), limit: limit, multiPV: 3)
        }
        return (evaluation, FactPack.text(game: game, evaluation: evaluation, player: player, playerElo: playerElo))
    }

    private static func user(_ text: String) -> JSONValue {
        .object(["role": .string("user"), "content": .string(text)])
    }

    private static func complaint(_ moves: [String]) -> String {
        "Diese Züge sind in der Stellung nicht möglich: \(moves.joined(separator: ", ")). Antworte neu und nenne nur "
            + "Züge aus den Fakten oder geprüfte Züge."
    }

    private static func neutralQuestion(_ game: ChessGame, player: Side) -> String {
        if game.checkedKing != nil { return "Dein König steht im Schach: Welche Antworten hast du, und welche ist die sicherste?" }
        if !Attacks.hanging(player, in: game.placement).isEmpty {
            return "Welche deiner Figuren ist angegriffen und nicht gedeckt?"
        }
        if !Attacks.hanging(player.opposite, in: game.placement).isEmpty {
            return "Welche Figur deines Gegners steht ohne Deckung?"
        }
        return "Was droht dein Gegner, und welche deiner Figuren kann noch mehr leisten?"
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

    private struct ReportDraft: Decodable {
        struct Moment: Decodable {
            var ply: Int
            var title, text: String
            var arrows: [Draft.Arrow]
            var marks: [Draft.Mark]
        }
        var summary: String
        var moments: [Moment]
        var training: String
    }
}
