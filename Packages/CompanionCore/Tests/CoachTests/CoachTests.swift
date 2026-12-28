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

func coach(_ http: FakeHTTP, key: String? = "sk-geheim") -> ModelCoach {
    ModelCoach(model: ClaudeAPI(apiKey: { key }, http: http), analyzer: FakeAnalyzer())
}

let openingEvaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(35), pv: ["g1f3", "b8c6"], depth: 12)])

func hints(_ http: FakeHTTP, key: String? = "sk-geheim") async throws -> HintSet {
    try await coach(http, key: key).hints(
        following: CoachMessage(text: "Was fehlt noch?"), for: opening(), evaluation: openingEvaluation, player: .white, playerElo: 1200)
}

func hintReply(_ idea: String, _ solution: String = "Springer nach f3 entwickelt eine Figur.") -> HTTPResponse {
    reply([["type": "text", "text": object(["idee": idea, "loesung": solution])]])
}

/// 1. e4 e5 2. Ke2: Weiß verstellt sich mit dem König den Weg.
func kingWalk() -> ChessGame { try! ChessGame(moves: ["e2e4", "e7e5", "e1e2"].map { ChessMove(uci: $0)! }) }

func kingWalkReview() -> GameReview {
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

/// Nach 1. e4 e5 fragt Weiß, was jetzt zu tun ist.
func ask(_ http: FakeHTTP, _ question: CoachQuestion = .keyPoint, on ply: Int = 1) async throws -> CoachMessage {
    try await coach(http).answer(question, on: ply, of: kingWalkReview(), in: kingWalk(), player: .white, playerElo: 1200)
}

@Suite struct RequestTests {
    @Test func headersAndBody() async throws {
        let http = FakeHTTP([hintReply("Entwickle eine Figur.")])
        _ = try await hints(http)
        let request = await http.requests[0]
        // Sonst setzte iOS App-Name, Systemversion und Sprachen des Geräts ein.
        #expect(request.value(forHTTPHeaderField: "user-agent") == "coach")
        #expect(request.value(forHTTPHeaderField: "accept-language") == "de")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-geheim")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        #expect(request.timeoutInterval == 120)
        let body = await http.body(0)
        #expect(body["model"] as? String == "claude-sonnet-5-6")
        #expect(body["fallbacks"] as? String == "default")
        #expect(body["max_tokens"] as? Int == 16000)
        for key in ["temperature", "top_p", "thinking", "tools", "stream"] { #expect(body[key] == nil) }
        let config = body["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "low")
        #expect((config?["format"] as? [String: Any])?["type"] as? String == "json_schema")
        #expect((body["system"] as? String)?.contains("Schachtrainer") == true)
        #expect(body["tools"] == nil)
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

@Suite struct QuestionTests {
    private func content(_ http: FakeHTTP) async -> String {
        ((await http.body(0)["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
    }

    @Test func oneRequestWithoutTools() async throws {
        let http = FakeHTTP([answer("Entwickle deine Figuren.", arrows: [arrow("g1", "f3")])])
        let message = try await ask(http)
        #expect(message.annotation.arrows.map(\.to) == [Square("f3")!])
        #expect(await http.requests.count == 1)
        let body = await http.body(0)
        #expect(body["tools"] == nil && (body["messages"] as? [Any])?.count == 1)
        #expect((body["system"] as? String)?.contains(CoachQuestion.keyPoint.text) == true)
    }

    /// Beide Fragen handeln von der gezeigten Stellung und dem, was jetzt kommt.
    @Test(arguments: [CoachQuestion.keyPoint, .opponentIdea])
    func whatComesNext(question: CoachQuestion) async throws {
        let http = FakeHTTP([answer("Entwickle deine Figuren.")])
        _ = try await ask(http, question)
        let facts = await content(http)
        #expect(facts.contains("Letzter Zug: Gegner: Bauer e7 nach e5"))
        #expect(facts.contains("Dein bester Zug: Springer g1 nach f3"))
        #expect(!facts.contains("König e2"))
    }

    /// Zu erkennen war der Fehler vor dem Zug. Gerechnet wird dafür nichts neu, die Auswertung kennt alles.
    @Test func warningSignLooksAtThePositionBefore() async throws {
        let http = FakeHTTP([answer("Dein König war noch gut geschützt.", marks: [["square": "e1", "tone": "bad"]])])
        let message = try await ask(http, .warningSign, on: 2)
        #expect(message.annotation == .none)
        let facts = await content(http)
        #expect(facts.contains("Deine Figuren (Weiß): König e1"))
        #expect(facts.contains("Dein gespielter Zug: König e1 nach e2 (Patzer)"))
    }

    /// Nach dem besseren Zug fragt der Nutzer eigens.
    @Test func warningSignKeepsTheBetterMoveSecret() async throws {
        let bad = answer("Dein König war noch gut geschützt. Du hättest den Springer nach f3 ziehen können.")
        let http = FakeHTTP([bad, bad])
        #expect(try await ask(http, .warningSign, on: 2).text == "Dein König war noch gut geschützt.")
        #expect(await http.bodyText(1).contains("Den besseren Zug nennst du nicht"))
    }

    /// Aus dem Modelltest: Wer sagt, was ungedeckt stand, verrät noch nicht, womit man es schlägt.
    @Test func namingTheTargetIsNoSpoiler() {
        let before = ChessGame(fen: "4k3/8/8/3b4/4P3/8/8/4K3 w - - 0 1")!, best = ChessMove(uci: "e4d5")!
        #expect(!CoachText.givesAway("Der Läufer auf d5 stand ungedeckt und griff deinen Bauern auf e4 an.", best, in: before))
        #expect(CoachText.givesAway("Du hättest den Läufer auf d5 mit dem Bauern schlagen können.", best, in: before))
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
        // Die Zeichnung kommt aus der Engine-Variante, nicht vom Modell.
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

    /// Bei einem Schlagzug darf die Idee das Ziel zeigen, aber nicht, womit man es schlägt.
    @Test(arguments: [
        ("Der Bauer auf b3 ist ungedeckt. Kannst du ihn gewinnen?", false),
        ("Dein Bauer kann den Bauern auf b3 schlagen.", true),
        ("Schau auf den Bauern b3.", false),
        ("Schlag auf b3 mit dem Bauern.", true),
    ])
    func captureTargetIsNoSpoiler(text: String, reveals: Bool) {
        let game = ChessGame(fen: "4k3/8/8/8/8/1p6/2P5/4K3 w - - 0 1")!
        #expect(MoveText.reveals(text, move: ChessMove(uci: "c2b3")!, in: game) == reveals)
    }

    @Test(arguments: ["Dxh7 gewinnt.", "Der Turm nach b6 gewinnt.", "Entwickle deine Figuren.", "...", "Zieh den Springer nach f3, denn"])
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

    @Test(arguments: ["Spiel Dxh7.", "Dein Turm auf d4 steht gut."])
    func wrongSentenceIsRetriedThenDropped(wrong: String) async throws {
        let bad = answer("Entwickle deine Figuren. \(wrong)", arrows: [arrow("d1", "h5")])
        let http = FakeHTTP([bad, bad])
        let message = try await ask(http)
        #expect(await http.requests.count == 2)
        #expect(await http.bodyText(1).contains("Das stimmt so nicht"))
        #expect(message.text == "Entwickle deine Figuren.")
        #expect(message.annotation == .none)
    }

    @Test func nothingButWrongSentencesIsNoAnswer() async throws {
        let bad = answer("Dein Turm auf d4 steht gut.")
        await #expect(throws: CoachError.unusableAnswer) { _ = try await ask(FakeHTTP([bad, bad])) }
    }
}

@Suite struct ReportTests {
    func game() -> ChessGame { kingWalk() }
    func review() -> GameReview { kingWalkReview() }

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

    @Test func emptyReportIsNoReport() async {
        await #expect(throws: CoachError.unusableAnswer) {
            try await coach(FakeHTTP([report(summary: "", text: "", plies: [])])).report(for: game(), review: review(), player: .white, playerElo: 1200)
        }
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

    @Test(arguments: ["Titel: König im Weg\n\n", "Moment 2: König im Weg\n\n", "Titel: König im Weg ", "König im Weg. ", ""])
    func repeatedTitleIsDropped(prefix: String) async throws {
        let http = FakeHTTP([report(text: prefix + "Dein König steht jetzt im Weg.")])
        let result = try await coach(http).report(for: game(), review: review(), player: .white, playerElo: 1200)
        #expect(result.moments[0].message.text == "Dein König steht jetzt im Weg.")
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

    func facts(_ fen: String, player: Side, _ fill: (inout FactPack, ChessGame) -> Void = { _, _ in }) -> String {
        let game = ChessGame(fen: fen)!
        var facts = FactPack(player: player, playerElo: 900)
        facts.addPosition(game)
        fill(&facts, game)
        return facts.text
    }

    func line(_ pv: String, _ score: Score = .centipawns(35)) -> EngineLine { EngineLine(score: score, pv: pv.split(separator: " ").map(String.init), depth: 9) }

    @Test func pinned() {
        let board = Placement(fen: "4k3/8/2n5/1B6/8/4r3/4N3/4K3")!
        #expect(Attacks.pinned(.black, in: board).map(\.piece) == [Square("c6")!])
        #expect(Attacks.pinned(.white, in: board).map(\.by) == [Square("e3")!])
    }

    @Test func positionInWords() {
        let text = facts("4k3/8/2n5/1B6/8/8/3P4/4K2R w K - 0 1", player: .black)
        #expect(text.contains("Spieler: Schwarz, Stärke etwa 900"))
        #expect(text.contains("Deine Figuren (Schwarz): König e8, Springer c6"))
        #expect(text.contains("Figuren des Gegners (Weiß): König e1, Turm h1, Läufer b5, Bauer d2"))
        #expect(text.contains("Material: du hast mehr: 1 Springer; der Gegner hat mehr: 1 Turm, 1 Läufer, 1 Bauer"))
        #expect(text.contains("Angegriffene Figuren von dir: Springer c6 (angegriffen von Läufer b5, ungedeckt)"))
        #expect(text.contains("Bei dir an den König gefesselt: Springer c6 durch Läufer b5"))
        #expect(text.contains("Freibauern des Gegners: d2"))
        #expect(text.contains("Rochade noch nicht verspielt: der Gegner kurz"))
        #expect(text.contains("Am Zug: der Gegner"))
    }

    @Test func candidateTellsEffectAndContinuation() {
        let text = facts(opening().fen, player: .white) { $0.addCandidates(PositionEvaluation(lines: [line("g1f3 b8c6 f1b5"), line("e1e2", .centipawns(-150))]), in: $1) }
        #expect(text.contains("Dein bester Zug: Springer g1 nach f3"))
        #expect(text.contains("greift neu an: Bauer e5 (ungedeckt)"))
        #expect(text.contains("Gesicherter Grund: Das bringt eine neue Figur ins Spiel."))
        #expect(text.contains("du: Springer g1 nach f3, Gegner: Springer b8 nach c6, du: Läufer f1 nach b5. Dabei wird nichts geschlagen"))
        #expect(text.contains("Dein 2. Zug zur Wahl (deutlich schwächer): König e1 nach e2"))
        #expect(text.contains("verstellt Läufer f1 den Weg"))
        // Kürzel verführen zum Abschreiben und werden falsch gelesen.
        #expect(!text.contains("Sf3") && !text.contains(opening().fen))
    }

    /// Aus dem Modelltest: Nach einem Schlagzug klang das Zurückschlagen, als ginge eine Figur verloren.
    @Test func candidatesCountWhatTheLastMoveTook() throws {
        var game = ChessGame(fen: "4k3/8/8/1p6/2b5/3B4/8/4K3 w - - 0 1")!
        try game.play(ChessMove(uci: "d3c4")!)
        var facts = FactPack(player: .white, playerElo: 900)
        facts.addCandidates(PositionEvaluation(lines: [line("b5c4")]), in: game, after: game.lastMove)
        #expect(facts.text.contains("Bilanz samt gespieltem Zug: du schlägst Läufer; der Gegner schlägt Läufer"))
    }

    @Test func effectsNameLostGuardsAndWeakSquares() {
        // Der Springer auf f3 deckt e5, der g-Bauer bewacht f3 und h3.
        let fen = "4k3/8/3b4/4P3/8/5N2/6P1/4K3 w - - 0 1"
        #expect(facts(fen, player: .white) { $0.addCandidates(PositionEvaluation(lines: [line("f3g1")]), in: $1) }.contains("lässt ohne Deckung: Bauer e5"))
        #expect(facts(fen, player: .white) { $0.addCandidates(PositionEvaluation(lines: [line("g2g4")]), in: $1) }.contains("neben dem König bewacht kein Bauer mehr: f3, h3"))
    }

    /// Der Springer auf c6 steht vor dem König und deckt den Bauern auf e5 nur scheinbar.
    @Test func pinnedGuardsAreMarked() {
        let text = facts("r1bqkbnr/ppp2ppp/2n5/4p3/Q1Pp4/5NP1/PP1PPPBP/RNB1K2R b KQkq - 1 6", player: .black)
        #expect(text.contains("Bauer e5 (angegriffen von Springer f3, gedeckt von Springer c6 (gefesselt))"))
    }

    @Test func pinnedPieceMayTakeItsPinner() {
        let text = facts("7k/8/8/3q4/4P3/8/6K1/8 w - - 0 1", player: .white)
        #expect(text.contains("Dame d5 (angegriffen von Bauer e4, ungedeckt)"))
        #expect(text.contains("Bei dir an den König gefesselt: Bauer e4 durch Dame d5"))
    }

    /// Aus dem Modelltest: „Gegner droht Schach: Dxc2+“ stand auch dort, wo das Schach nur die Dame verliert.
    @Test func onlyRealThreatsCount() {
        let mate = "6k1/5ppp/8/8/8/8/r4PPP/6K1 w - - 0 1"
        let text = facts(mate, player: .white) { $0.addThreat(line("a2a1", .mate(1)), in: FactPack.flipped($1)!) }
        #expect(text.contains("Drohung des Gegners, wenn du nichts dagegen tust: Gegner: Turm a2 nach a1 (Matt)"))
        let quiet = "6k1/5ppp/8/8/8/2q5/3PPPPP/3QK3 w - - 0 1"
        let calm = facts(quiet, player: .white) { $0.addThreat(line("c3c6"), in: FactPack.flipped($1)!) }
        #expect(calm.contains("weder Matt noch einen Materialgewinn"))
        #expect(!calm.contains("Schach"))
    }

    @Test func threatNamesWhatGetsLost() {
        let text = facts("4k3/8/8/3b4/8/5N2/P7/4K3 w - - 0 1", player: .white) { $0.addThreat(line("d5f3 e1f2"), in: FactPack.flipped($1)!) }
        #expect(text.contains("Gegner: Läufer d5 schlägt Springer f3, du: König e1 nach f2. Bilanz: der Gegner schlägt Springer"))
    }

    @Test func mistakeComparesBothMoves() {
        var facts = FactPack(player: .white, playerElo: 900)
        facts.addMistake(MoveFacts(before: opening(), move: ChessMove(uci: "e1e2")!, scoreBefore: .centipawns(30), scoreAfter: .centipawns(-150),
                                   best: [ChessMove(uci: "g1f3")!], reply: [ChessMove(uci: "d7d5")!])!)
        #expect(facts.text.contains("Dein gespielter Zug: König e1 nach e2 (Patzer)"))
        #expect(facts.text.contains("Stärkste Antwort: Bauer d7 nach d5"))
        #expect(facts.text.contains("Vorher: die Stellung ist ausgeglichen. Jetzt: der Gegner steht etwas besser."))
        #expect(facts.text.contains("nicht verraten"))
    }

    /// Aus dem Modelltest: Der im gespielten Zug gewonnene Bauer fehlte, und das Modell machte aus dem Tausch einen Verlust.
    @Test func mistakeBalanceCountsThePlayedMove() {
        var facts = FactPack(player: .white, playerElo: 900)
        let before = ChessGame(fen: "r1bqkb1r/pp3pp1/2np1n1p/2p1p1B1/3PP3/2P2N2/PP2BPPP/RN1QK2R w KQkq - 0 7")!
        facts.addMistake(MoveFacts(before: before, move: ChessMove(uci: "d4e5")!, scoreBefore: .centipawns(82), scoreAfter: .centipawns(-59),
                                   best: [ChessMove(uci: "g5f6")!], reply: ["h6g5", "e5f6", "d8f6"].map { ChessMove(uci: $0)! })!)
        #expect(facts.text.contains("Bilanz samt gespieltem Zug: du schlägst Bauer, Springer; der Gegner schlägt Läufer, Bauer"))
    }
}

@Suite struct ClaimTests {
    /// Schwarz: Dd8, Lf8, Lc8, Sc6. Weiß: Da4, Sf3. Aus dem Modelltest.
    let claims = Claims([ChessGame(fen: "r1bqkbnr/ppp2ppp/2n5/4p3/Q1Pp4/5NP1/PP1PPPBP/RNB1K2R b KQkq - 1 6")!], player: .black)

    @Test(arguments: [
        "Deine Dame auf a4 greift den Springer an.",
        "Zieh den Läufer von f8 nach d7.",
        "Der Turm auf d4 steht gut.",
        "Der gegnerische Springer auf c6 ist gefesselt.",
        "Dein Springer auf c6 ist ungedeckt.",
    ])
    func wrongStatements(text: String) { #expect(!claims.errors(in: text).isEmpty) }

    @Test(arguments: [
        "Die Dame auf a4 greift deinen Springer auf c6 an.",
        "Zieh den Läufer von c8 nach d7. Dann ist dein Springer auf c6 nicht mehr gefesselt.",
        "Dein Gegner droht, mit dem Springer den Bauern auf e5 zu schlagen.",
        "Zieh den Läufer nach d7.",
        "Du hättest mit deinem Damenzug nach d6 den Bauern auf e5 decken können.",
        "Der Bauer auf e5 ist ungedeckt, wenn der Springer nicht wegziehen darf.",
        "Halte die Mitte und bring deinen König in Sicherheit.",
    ])
    func correctStatements(text: String) { #expect(claims.errors(in: text) == []) }
}
