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

func coach(_ http: FakeHTTP, model: ClaudeModel = .opus, key: String? = "sk-geheim") -> ClaudeCoach {
    ClaudeCoach(apiKey: { key }, model: { model }, http: http, analyzer: FakeAnalyzer())
}

func hint(_ http: FakeHTTP, _ level: HintLevel) async throws -> CoachMessage {
    try await coach(http).hint(for: opening(), player: .white, playerElo: 1200, level: level)
}

@Suite struct RequestTests {
    @Test func headersAndBody() async throws {
        let http = FakeHTTP([answer("Entwickle eine Figur.")])
        _ = try await hint(http, .idea)
        let request = await http.requests[0]
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-geheim")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        #expect(request.timeoutInterval == 120)
        let body = await http.body(0)
        #expect(body["model"] as? String == "claude-opus-5-6")
        #expect(body["fallbacks"] as? String == "default")
        #expect(body["max_tokens"] as? Int == 16000)
        for key in ["temperature", "top_p", "thinking", "tool_choice", "stream"] { #expect(body[key] == nil) }
        let config = body["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "low")
        #expect((config?["format"] as? [String: Any])?["type"] as? String == "json_schema")
        let system = body["system"] as? [[String: Any]]
        #expect((system?.first?["cache_control"] as? [String: String]) == ["type": "ephemeral"])
    }

    @Test func haikuWithoutFallback() async throws {
        let http = FakeHTTP([answer("Gut.")])
        _ = try await coach(http, model: .haiku).hint(for: opening(), player: .white, playerElo: 1200, level: .idea)
        #expect(await http.requests[0].value(forHTTPHeaderField: "anthropic-beta") == nil)
        #expect(await http.body(0)["fallbacks"] == nil)
    }

    @Test func missingKey() async {
        let http = FakeHTTP()
        await #expect(throws: CoachError.missingKey) {
            _ = try await coach(http, key: nil).hint(for: opening(), player: .white, playerElo: 1200, level: .idea)
        }
        #expect(await http.requests.isEmpty)
    }

    @Test(arguments: [(401, CoachError.invalidKey), (403, .invalidKey), (429, .rateLimited), (529, .overloaded),
                      (503, .overloaded), (400, .server(400, "Fehler bei ***"))])
    func httpErrors(status: Int, expected: CoachError) async {
        let body = Data(object(["error": ["message": "Fehler bei sk-geheim"]]).utf8)
        let http = FakeHTTP([HTTPResponse(status: status, body: body)])
        await #expect(throws: expected) { _ = try await hint(http, .idea) }
    }

    @Test func offline() async {
        let http = FakeHTTP(failure: URLError(.notConnectedToInternet))
        await #expect(throws: CoachError.offline) { _ = try await hint(http, .idea) }
    }

    @Test func stopReasons() async {
        for (stop, expected, count) in [("refusal", CoachError.refused, 1), ("max_tokens", .unusableAnswer, 1),
                                        ("schema_enforcement_failed", .unusableAnswer, 2)] {
            let http = FakeHTTP([reply([], stop: stop), reply([], stop: stop), reply([], stop: stop)])
            await #expect(throws: expected) { _ = try await hint(http, .idea) }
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
        _ = try await hint(http, .solution)
        let messages = await http.body(1)["messages"] as! [[String: Any]]
        #expect(messages.count == 3)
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
        _ = try await hint(http, .solution)
        let messages = await http.body(1)["messages"] as! [[String: Any]]
        let results = messages[2]["content"] as! [[String: Any]]
        #expect(results.map { ($0["is_error"] as? Bool) ?? false } == [false, false, false, false, true])
    }
}

@Suite struct HintTests {
    @Test(arguments: ["Spiel Sf3.", "Nf3 ist stark.", "Zieh g1-f3.", "g1f3!", "Der Springer gehört nach f3."])
    func detectsRevealedMove(text: String) async throws {
        let http = FakeHTTP([answer(text, arrows: [arrow("g1", "f3")]), answer(text, arrows: [arrow("g1", "f3")])])
        let message = try await hint(http, .question)
        #expect(await http.requests.count == 2)
        #expect(message.annotation.arrows.isEmpty)
        #expect(!message.text.contains("f3"))
        #expect(message.text.hasSuffix("?"))
    }

    @Test func retrySucceeds() async throws {
        let http = FakeHTTP([answer("Spiel Sf3."), answer("Welche Figur steht noch zu Hause?")])
        let message = try await hint(http, .idea)
        #expect(message.text == "Welche Figur steht noch zu Hause?")
    }

    @Test func onlyArrowRevealsKeepsText() async throws {
        let bad = answer("Denk an die Entwicklung.", arrows: [arrow("g1", "f3")])
        let http = FakeHTTP([bad, bad])
        let message = try await hint(http, .idea)
        #expect(message.text == "Denk an die Entwicklung.")
        #expect(message.annotation.arrows.isEmpty)
    }

    @Test func solutionMayName() async throws {
        let http = FakeHTTP([answer("Spiel Sf3.", arrows: [arrow("g1", "f3")])])
        let message = try await hint(http, .solution)
        #expect(message.annotation.arrows.count == 1)
    }
}

@Suite struct ValidationTests {
    @Test func annotationsAreCleanedAndLimited() async throws {
        let arrows = [arrow("z9", "e4"), arrow("g1", "f3"), arrow("g1", "f3"), arrow("a2", "a2")]
            + ["a3", "b3", "c3", "d3"].map { arrow("a1", $0) }
        let marks = ["a1", "a1", "b1", "c1", "d1", "e1", "f1", "g1", "k0"].map { ["square": $0, "tone": "bad"] }
        let http = FakeHTTP([answer("Sieh dir das an.", arrows: arrows, marks: marks)])
        let message = try await hint(http, .solution)
        #expect(message.annotation.arrows.count == 4)
        #expect(message.annotation.arrows.first?.to == Square("f3"))
        #expect(message.annotation.marks.count == 6)
    }

    @Test func illegalMoveIsRetriedThenAnnotationDropped() async throws {
        let bad = answer("Spiel Dxh7.", arrows: [arrow("d1", "h5")])
        let http = FakeHTTP([bad, bad])
        let message = try await hint(http, .solution)
        #expect(await http.requests.count == 2)
        #expect(message.text == "Spiel Dxh7.")
        #expect(message.annotation == .none)
    }

    @Test func legalLinesAreAccepted() async throws {
        let http = FakeHTTP([answer("Nach Sf3 Sc6 Lb5 steht der Läufer aktiv, auch Qh5 und e4 sind kein Problem.")])
        _ = try await hint(http, .solution)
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
    func review() -> GameReview {
        let move = ReviewedMove(ply: 0, side: .white, san: "e4", move: ChessMove(uci: "e2e4")!,
                                scoreBefore: .centipawns(30), scoreAfter: .centipawns(-200), winBefore: 53, winAfter: 32,
                                judgement: .blunder, bestMove: ChessMove(uci: "d2d4"), bestLine: ["d4", "d5"])
        return GameReview(moves: [move], accuracyWhite: 40, accuracyBlack: 100)
    }

    func report(_ plies: [Int]) -> HTTPResponse {
        let moments = plies.map { ply -> [String: Any] in
            ["ply": ply, "title": "Zentrum", "text": "d4 war stärker.", "arrows": [arrow("d2", "d4")], "marks": [Any]()]
        }
        return reply([["type": "text", "text": object(["summary": "Kurz.", "moments": moments, "training": "Eröffnung."])]])
    }

    @Test func onlyOfferedPlies() async throws {
        let http = FakeHTTP([report([0, 7]), report([0, 7])])
        let result = try await coach(http).report(for: opening(), review: review(), player: .white, playerElo: 1200)
        #expect(await http.requests.count == 2)
        #expect(result.moments.map(\.ply) == [0])
        #expect(result.moments[0].message.annotation.arrows.count == 1)
        let config = await http.body(0)["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "medium")
        #expect(await http.body(0)["tools"] == nil)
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
