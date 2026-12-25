import Analysis
import ChessDomain
import EngineKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import Coach

actor FakeHTTP: HTTPClient {
    private var replies: [HTTPResponse]
    private let failure: URLError?
    private(set) var requests: [URLRequest] = []
    init(_ replies: [HTTPResponse] = [], failure: URLError? = nil) { self.replies = replies; self.failure = failure }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        if let failure { throw failure }
        return replies.isEmpty ? HTTPResponse(status: 500, body: Data()) : replies.removeFirst()
    }
    func body(_ index: Int) -> sending [String: Any] {
        (try? JSONSerialization.jsonObject(with: requests[index].httpBody ?? Data())) as? [String: Any] ?? [:]
    }
    func bodyText(_ index: Int) -> String { String(decoding: requests[index].httpBody ?? Data(), as: UTF8.self) }
}

struct FakeAnalyzer: PositionAnalyzer {
    var pv: [String] = ["g1f3", "b8c6"]
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let pv = position.moves.count == 2 ? self.pv : []
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(35), pv: pv, depth: 12)])
    }
}

func object(_ value: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self) }

func reply(_ content: [[String: Any]], stop: String = "end_turn") -> HTTPResponse {
    HTTPResponse(status: 200, body: Data(object(["content": content, "stop_reason": stop]).utf8))
}

func answer(_ text: String, arrows: [[String: String]] = [], marks: [[String: String]] = []) -> HTTPResponse {
    reply([["type": "text", "text": object(["text": text, "arrows": arrows, "marks": marks])]])
}

func arrow(_ from: String, _ to: String) -> [String: String] { ["from": from, "to": to, "tone": "good"] }

func opening() -> ChessGame {
    try! ChessGame(moves: ["e2e4", "e7e5"].map { ChessMove(uci: $0)! })
}

func coach(_ http: FakeHTTP, model: ClaudeModel = .standard, key: String? = "sk-geheim") -> ClaudeCoach {
    ClaudeCoach(apiKey: { key }, model: { model }, http: http, analyzer: FakeAnalyzer())
}

let openingEvaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(35), pv: ["g1f3", "b8c6"], depth: 12)])

func hints(_ http: FakeHTTP, model: ClaudeModel = .standard, key: String? = "sk-geheim") async throws -> HintSet {
    try await coach(http, model: model, key: key).hints(
        following: CoachMessage(text: "Was fehlt noch?"), for: opening(), evaluation: openingEvaluation, player: .white, playerElo: 1200)
}

func hintReply(_ idea: String, _ solution: String = "Springer nach f3 entwickelt eine Figur.") -> HTTPResponse {
    reply([["type": "text", "text": object(["idee": idea, "loesung": solution])]])
}

func ask(_ http: FakeHTTP) async throws -> CoachMessage {
    try await coach(http).answer("Warum?", about: opening(), player: .white, playerElo: 1200, history: [])
}

@Suite struct RequestTests {
    @Test func headersAndBody() async throws {
        let http = FakeHTTP([hintReply("Entwickle eine Figur.")])
        _ = try await hints(http)
        let request = await http.requests[0]
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-geheim")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        #expect(request.timeoutInterval == 120)
        let body = await http.body(0)
        #expect(body["model"] as? String == "claude-sonnet-5-6")
        #expect(body["fallbacks"] as? String == "default")
        #expect(body["max_tokens"] as? Int == 16000)
        for key in ["temperature", "top_p", "thinking", "tool_choice", "stream"] { #expect(body[key] == nil) }
        let config = body["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "low")
        #expect((config?["format"] as? [String: Any])?["type"] as? String == "json_schema")
        #expect((body["system"] as? String)?.contains("Schachtrainer") == true)
        #expect(body["tools"] == nil)
        #expect(body["cache_control"] == nil)
    }

    @Test func storedModel() {
        #expect(ClaudeModel(stored: nil) == .sonnet)
        #expect(ClaudeModel(stored: "claude-opus-5-6") == .sonnet)
        #expect(ClaudeModel(stored: "claude-haiku-5-5") == .haiku)
    }

    @Test func haikuWithoutFallback() async throws {
        let http = FakeHTTP([hintReply("Gut.")])
        _ = try await hints(http, model: .haiku)
        #expect(await http.requests[0].value(forHTTPHeaderField: "anthropic-beta") == nil)
        #expect(await http.body(0)["fallbacks"] == nil)
    }

    @Test func missingKey() async {
        let http = FakeHTTP()
        await #expect(throws: CoachError.missingKey) {
            _ = try await hints(http, key: nil)
        }
        #expect(await http.requests.isEmpty)
    }

    @Test(arguments: [(401, CoachError.invalidKey), (403, .invalidKey), (429, .rateLimited), (529, .overloaded),
                      (503, .overloaded), (400, .server(400, "Fehler bei ***"))])
    func httpErrors(status: Int, expected: CoachError) async {
        let body = Data(object(["error": ["message": "Fehler bei sk-geheim"]]).utf8)
        let http = FakeHTTP([HTTPResponse(status: status, body: body)])
        await #expect(throws: expected) { _ = try await hints(http) }
    }

    @Test func offline() async {
        let http = FakeHTTP(failure: URLError(.notConnectedToInternet))
        await #expect(throws: CoachError.offline) { _ = try await hints(http) }
    }

    @Test func stopReasons() async {
        for (stop, expected, count) in [("refusal", CoachError.refused, 1), ("max_tokens", .unusableAnswer, 1),
                                        ("schema_enforcement_failed", .unusableAnswer, 2)] {
            let http = FakeHTTP([reply([], stop: stop), reply([], stop: stop), reply([], stop: stop)])
            await #expect(throws: expected) { _ = try await hints(http) }
            #expect(await http.requests.count == count)
        }
    }
}

@Suite struct ToolLoopTests {
    func use(_ id: String, _ moves: [String]) -> [String: Any] {
        ["type": "tool_use", "id": id, "name": "variante_pruefen", "input": ["zuege": moves]]
    }

    @Test func runsAllCallsAndKeepsUnknownBlocks() async throws {
        let thinking: [String: Any] = ["type": "thinking", "thinking": "", "signature": "abc+/="]
        let http = FakeHTTP([
            reply([thinking, use("a", ["Sf3"]), use("b", ["Ke3"])], stop: "tool_use"),
            answer("Sf3 entwickelt den Springer."),
        ])
        _ = try await ask(http)
        let messages = await http.body(1)["messages"] as! [[String: Any]]
        #expect(messages.count == 3)
        #expect((await http.body(1)["cache_control"] as? [String: String]) == ["type": "ephemeral"])
        let echoed = messages[1]["content"] as! [[String: Any]]
        #expect(echoed.count == 3)
        #expect(echoed[0]["signature"] as? String == "abc+/=")
        let results = messages[2]["content"] as! [[String: Any]]
        #expect(results.map { $0["tool_use_id"] as? String } == ["a", "b"])
        #expect(results[0]["is_error"] == nil)
        #expect(results[1]["is_error"] as? Bool == true)
        #expect((results[1]["content"] as! String).contains("Ke2"))
    }

    @Test func atMostFourCalls() async throws {
        let http = FakeHTTP([
            reply((1...5).map { use("t\($0)", ["g1f3"]) }, stop: "tool_use"),
            answer("Entwickle deine Figuren."),
        ])
        _ = try await ask(http)
        let messages = await http.body(1)["messages"] as! [[String: Any]]
        let results = messages[2]["content"] as! [[String: Any]]
        #expect(results.map { ($0["is_error"] as? Bool) ?? false } == [false, false, false, false, true])
    }
}

@Suite struct HintTests {
    @Test func oneRequestForAllLevels() async throws {
        let http = FakeHTTP([hintReply("Denk an deine Leichtfiguren.")])
        let result = try await hints(http)
        #expect(await http.requests.count == 1)
        #expect(result.question.text == "Was fehlt noch?")
        #expect(result.idea.text == "Denk an deine Leichtfiguren.")
        #expect(result.solution.text == "Springer nach f3 entwickelt eine Figur.")
        // Die Zeichnung kommt aus der Engine-Variante, nicht von Claude.
        #expect(result.solution.annotation.arrows.map(\.to) == [Square("f3")!])
        #expect(await http.bodyText(0).contains("Was fehlt noch?"))
    }

    /// C4: Statt neu anzufragen, springt der lokale Text ein.
    @Test(arguments: ["Spiel Sf3.", "Nf3 ist stark.", "Zieh g1-f3.", "Der Springer gehört nach f3.", ""])
    func revealingIdeaIsReplacedWithoutSecondRequest(text: String) async throws {
        let http = FakeHTTP([hintReply(text)])
        let result = try await hints(http)
        #expect(await http.requests.count == 1)
        #expect(!result.idea.text.isEmpty && !result.idea.text.contains("f3"))
    }

    @Test(arguments: ["Dxh7 gewinnt.", "Der Turm nach b6 gewinnt."])
    func inventedSolutionIsReplaced(text: String) async throws {
        let result = try await hints(FakeHTTP([hintReply("Entwickle dich.", text)]))
        #expect(result.solution.text.hasPrefix("Zieh den Springer nach f3."))
    }

    @Test func explainsMistakeOrGivesUp() async throws {
        let facts = MoveFacts(before: opening(), move: ChessMove(uci: "e1e2")!, scoreBefore: .centipawns(30), scoreAfter: .centipawns(-150),
                              best: [ChessMove(uci: "g1f3")!], reply: [ChessMove(uci: "d7d5")!])!
        let good = reply([["type": "text", "text": object(["text": "Dein König steht jetzt deinen eigenen Figuren im Weg."])]])
        #expect(try await coach(FakeHTTP([good])).explain(facts, playerElo: 900).text.hasPrefix("Dein König"))
        let bad = reply([["type": "text", "text": object(["text": "Nach Dh4 bist du verloren."])]])
        await #expect(throws: CoachError.unusableAnswer) { try await coach(FakeHTTP([bad])).explain(facts, playerElo: 900) }
    }
}

@Suite struct ValidationTests {
    @Test func annotationsAreCleanedAndLimited() async throws {
        let arrows = [arrow("z9", "e4"), arrow("g1", "f3"), arrow("g1", "f3"), arrow("a2", "a2")]
            + ["a3", "b3", "c3", "d3"].map { arrow("a1", $0) }
        let marks = ["a1", "a1", "b1", "c1", "d1", "e1", "f1", "g1", "k0"].map { ["square": $0, "tone": "bad"] }
        let http = FakeHTTP([answer("Sieh dir das an.", arrows: arrows, marks: marks)])
        let message = try await ask(http)
        #expect(message.annotation.arrows.count == 4)
        #expect(message.annotation.arrows.first?.to == Square("f3"))
        #expect(message.annotation.marks.count == 6)
    }

    @Test func illegalMoveIsRetriedThenAnnotationDropped() async throws {
        let bad = answer("Spiel Dxh7.", arrows: [arrow("d1", "h5")])
        let http = FakeHTTP([bad, bad])
        let message = try await ask(http)
        #expect(await http.requests.count == 2)
        #expect(message.text == "Spiel Dxh7.")
        #expect(message.annotation == .none)
    }

    @Test func legalLinesAreAccepted() async throws {
        let http = FakeHTTP([answer("Nach Sf3 Sc6 Lb5 steht der Läufer aktiv, auch Qh5 und e4 sind kein Problem.")])
        _ = try await ask(http)
        #expect(await http.requests.count == 1)
    }

    @Test func followUpKeepsHistory() async throws {
        let http = FakeHTTP([answer("Weil er das Zentrum angreift.")])
        let message = try await coach(http).answer("Warum?", about: opening(), player: .white, playerElo: 1200,
                                                   history: [CoachExchange(question: "Was nun?", answer: "Entwickle.")])
        #expect(message.text.hasPrefix("Weil"))
        let messages = await http.body(0)["messages"] as! [[String: Any]]
        #expect(messages.map { $0["role"] as? String } == ["user", "assistant", "user"])
    }
}

@Suite struct ReportTests {
    /// 1. e4 e5 2. Ke2: Der König verliert die Rochade.
    func game() -> ChessGame { try! ChessGame(moves: ["e2e4", "e7e5", "e1e2"].map { ChessMove(uci: $0)! }) }

    func review() -> GameReview {
        let quiet = ["e4", "e5"].enumerated().map { ply, san in
            ReviewedMove(ply: ply, side: ply == 0 ? .white : .black, san: san, move: ChessMove(uci: ply == 0 ? "e2e4" : "e7e5")!,
                         scoreBefore: .centipawns(30), scoreAfter: .centipawns(30), winBefore: 53, winAfter: 53,
                         judgement: .best, bestMove: nil, bestLine: [san])
        }
        let king = ReviewedMove(ply: 2, side: .white, san: "Ke2", move: ChessMove(uci: "e1e2")!,
                                scoreBefore: .centipawns(30), scoreAfter: .centipawns(-200), winBefore: 53, winAfter: 32,
                                judgement: .blunder, bestMove: ChessMove(uci: "g1f3"), bestLine: ["Nf3", "Nc6"])
        return GameReview(moves: quiet + [king], accuracyWhite: 40, accuracyBlack: 100)
    }

    func report(summary: String = "Kurz.", title: String = "König im Weg", text: String, plies: [Int] = [2]) -> HTTPResponse {
        let moments = plies.map { ["ply": $0, "titel": title, "text": text] as [String: Any] }
        return reply([["type": "text", "text": object(["fazit": summary, "momente": moments, "uebung": "Eröffnung."])]])
    }

    @Test func oneRequestAndOneMomentPerHighlight() async throws {
        let http = FakeHTTP([report(text: "Dein König steht jetzt im Weg.", plies: [2, 7])])
        let result = try await coach(http).report(for: game(), review: review(), player: .white, playerElo: 1200)
        #expect(await http.requests.count == 1)
        #expect(result.summary == "Kurz.")
        #expect(result.moments.map(\.ply) == [2])
        #expect(result.moments[0].title == "König im Weg")
        #expect(result.moments[0].message.text == "Dein König steht jetzt im Weg.")
        let config = await http.body(0)["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "low")
        #expect(await http.body(0)["tools"] == nil)
    }

    /// Aus einem Praxistest: Der erste Text nahm die Antwort auf „Was wäre besser gewesen?“ vorweg.
    @Test(arguments: [
        ("Dein Königszug blockiert den Läufer.\n\nBesser wäre es gewesen, den Springer nach f3 zu ziehen. Damit hättest du den Bauern angegriffen.",
         "Dein Königszug blockiert den Läufer."),
        ("Dein König steht im Weg. Du hättest den Springer nach f3 ziehen können.", "Dein König steht im Weg."),
        ("Vorher war deine Stellung besser. Achte darauf, dass der König sicher steht.",
         "Vorher war deine Stellung besser. Achte darauf, dass der König sicher steht."),
    ])
    func betterMoveStaysSecret(text: String, expected: String) async throws {
        let http = FakeHTTP([report(text: text)])
        let result = try await coach(http).report(for: game(), review: review(), player: .white, playerElo: 1200)
        let local = LocalCoach.report(for: game(), review: review(), player: .white)
        #expect(result.moments[0].message.text == expected)
        #expect(result.moments[0].title == (text == expected ? "König im Weg" : local.moments[0].title))

        // Dasselbe gilt für Berichte, die schon gespeichert sind.
        var stored = local
        stored.moments[0].message.text = text
        #expect(stored.withoutBetterMoves(review(), in: game()).moments[0].message.text == expected)
    }

    @Test func textThatOnlyNamesTheBetterMoveIsReplaced() async throws {
        let text = "Springer nach f3 war besser."
        let result = try await coach(FakeHTTP([report(text: text)])).report(for: game(), review: review(), player: .white, playerElo: 1200)
        var stored = LocalCoach.report(for: game(), review: review(), player: .white)
        #expect(result.moments == stored.moments)
        stored.moments[0].message.text = text
        #expect(stored.withoutBetterMoves(review(), in: game()).moments.isEmpty)
    }

    /// Aus einem Praxistest: „Lxd5 im 14. Zug“ versteht ohne Brett niemand.
    @Test(arguments: ["Entscheidend war Lxd5 im 14. Zug.", "Der Läufer auf d5 hat gefehlt.", ""])
    func summaryWithNotationIsReplaced(summary: String) async throws {
        let result = try await coach(FakeHTTP([report(summary: summary, title: "Fehler auf e2", text: "Der Turm nach b6 fehlt.")]))
            .report(for: game(), review: review(), player: .white, playerElo: 1200)
        let local = LocalCoach.report(for: game(), review: review(), player: .white)
        #expect(result.summary == local.summary)
        #expect(result.moments == local.moments)
    }
}

@Suite struct FactTests {
    @Test func attacks() {
        let board = Placement(fen: "4k3/8/8/3n4/8/4P3/8/3RK2B")!
        #expect(Attacks.attackers(of: Square("d5")!, by: .white, in: board).sorted() == [Square("d1")!, Square("h1")!])
        #expect(Attacks.attackers(of: Square("d4")!, by: .white, in: board).sorted() == [Square("d1")!, Square("e3")!])
        #expect(Attacks.attackers(of: Square("e3")!, by: .black, in: board) == [Square("d5")!])
        #expect(Attacks.hanging(.black, in: board) == [Square("d5")!])
        #expect(Attacks.hanging(.white, in: board) == [Square("e3")!, Square("h1")!].filter {
            !Attacks.attackers(of: $0, by: .black, in: board).isEmpty
        })
    }

    @Test func factPack() {
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(35), pv: ["g1f3", "b8c6"], depth: 9)])
        let text = FactPack.text(game: opening(), evaluation: evaluation, player: .black, playerElo: 900)
        #expect(text.contains(opening().fen))
        #expect(text.contains("Am Zug: Weiß"))
        #expect(text.contains("Spieler: Schwarz"))
        #expect(text.contains("900"))
        #expect(text.contains("-0,35: Sf3 Sc6"))
        #expect(text.contains("Material: ausgeglichen"))
    }

    @Test func threats() {
        let game = ChessGame(fen: "6k1/5ppp/8/8/8/8/r4PPP/6K1 w - - 0 1")!
        let text = FactPack.text(game: game, evaluation: PositionEvaluation(lines: []), player: .white, playerElo: 900)
        #expect(text.contains("Gegner droht Matt: Ta1#"))
    }
}
