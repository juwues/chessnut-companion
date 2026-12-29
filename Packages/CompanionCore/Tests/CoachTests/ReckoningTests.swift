import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import Coach

/// Weiß gewinnt mit Dame schlägt d8: Schlägt der Turm zurück, setzt der andere Turm auf d8 matt.
private let backRank = "r2r2k1/5ppp/8/8/8/8/3Q1PPP/3R2K1 w - - 0 1"

/// Kennt nur die Varianten, die ein Test ihr gibt.
private struct ScriptedAnalyzer: PositionAnalyzer {
    var lines: [String: EngineLine] = [
        "d2d8 a8d8": EngineLine(score: .mate(1), pv: ["d1d8"], depth: 20),
        "d2d8": EngineLine(score: .mate(-1), pv: ["a8d8", "d1d8"], depth: 20),
        "h2h3": EngineLine(score: .centipawns(600), pv: ["d8d2", "d1d2"], depth: 20),
    ]
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        guard let line = lines[position.moves.joined(separator: " ")] else { throw EngineError.failed("nicht vorgesehen") }
        return PositionEvaluation(lines: [line])
    }
}

private func facts() -> MoveFacts {
    MoveFacts(before: ChessGame(fen: backRank)!, move: ChessMove(uci: "h2h3")!, scoreBefore: .mate(2), scoreAfter: .centipawns(-600),
              best: ["d2d8", "a8d8", "d1d8"].compactMap(ChessMove.init(uci:)), reply: ["d8d2", "d1d2"].compactMap(ChessMove.init(uci:)))!
}

private func coach(_ http: FakeHTTP) -> ReckoningCoach {
    ReckoningCoach(apiKey: { "sk-geheim" }, http: http, analyzer: ScriptedAnalyzer())
}

private func calls(_ variants: [[String]], id: String = "toolu_1") -> HTTPResponse {
    reply([["type": "thinking", "thinking": "", "signature": "abc"],
           ["type": "tool_use", "id": id, "name": "rechne", "input": ["varianten": variants]]], stop: "tool_use")
}

private let cause = "Deine Dame stand dem Turm auf d8 gegenüber. Jetzt kann dein Gegner sie mit dem Turm schlagen."
private let better = "Du hättest besser mit der Dame den Turm auf d8 geschlagen. Danach wäre die Grundreihe deines Gegners offen gewesen."
private let objection = "Dann ist deine Dame weg, aber dein Turm schlägt auf d8 und setzt matt."

private func talk(_ cause: String = cause, _ better: String = better, _ objection: String = objection) -> HTTPResponse {
    HTTPResponse(status: 200, body: Data(object([
        "content": [["type": "text", "text": object(["ursache": cause, "besser": better, "einwand": objection])]],
        "stop_reason": "end_turn",
        "usage": ["input_tokens": 1000, "output_tokens": 200, "cache_read_input_tokens": 400, "cache_creation_input_tokens": 100],
    ]).utf8))
}

@Suite struct ReckoningTests {
    @Test func calculatesBeforeAnswering() async throws {
        let http = FakeHTTP([calls([["d2d8", "a8d8"], ["h2h3"]]), talk()])
        let result = try await coach(http).explain(facts(), playerElo: 1200)
        #expect(result.cause == cause && result.better == better && result.objection == objection)
        #expect(result.ledger.rounds == 1 && result.ledger.variants == 2 && result.ledger.requests == 2)
        #expect(result.ledger.replaced.isEmpty && !result.ledger.isCorrected)
        #expect(result.ledger.outputTokens == 200 && result.ledger.cacheReadTokens == 400)

        let first = await http.body(0), second = await http.body(1)
        let tool = (first["tools"] as? [[String: Any]])?.first
        #expect(tool?["name"] as? String == "rechne" && tool?["strict"] as? Bool == true)
        #expect((first["output_config"] as? [String: Any])?["format"] != nil)
        // Denkblöcke gehen unverändert zurück, sonst lehnt die API die nächste Runde ab.
        let messages = second["messages"] as? [[String: Any]] ?? []
        #expect(messages.count == 3)
        #expect((messages[1]["content"] as? [[String: Any]])?.first?["signature"] as? String == "abc")
        let answer = (messages[2]["content"] as? [[String: Any]])?.first
        #expect(answer?["type"] as? String == "tool_result" && answer?["tool_use_id"] as? String == "toolu_1")
        let told = answer?["content"] as? String ?? ""
        #expect(told.contains("du setzt mit dem nächsten Zug matt"))
        #expect(told.contains("Turm d1 schlägt Turm d8 (Matt)"))
        #expect(told.contains("du schlägst Turm, Turm; der Gegner schlägt Dame"))
    }

    @Test func factsNameTheObviousRecapture() async throws {
        let http = FakeHTTP([calls([["d2d8", "a8d8"]]), talk()])
        _ = try await coach(http).explain(facts(), playerElo: 1200)
        #expect(await http.bodyText(0).contains("d2d8, a8d8"))
    }

    /// Dame und Turm können auf d8 zurückschlagen. Gefragt wird nach dem billigeren, sonst mischt die Antwort zwei Varianten.
    @Test func asksAboutOneRecaptureOnly() async throws {
        let game = ChessGame(fen: "r2r2k1/4qppp/8/8/8/8/3Q1PPP/3R2K1 w - - 0 1")!
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: ["d2d8", "a8d8"], depth: 20)])
        let http = FakeHTTP([talk("", "Schlag mit der Dame den Turm auf d8.", objection), talk("", "Schlag mit der Dame den Turm auf d8.", objection)])
        let result = try await coach(http).tip(for: game, evaluation: evaluation, playerElo: 1200)
        let body = await http.bodyText(0)
        #expect(body.contains("d2d8, a8d8") && !body.contains("e7d8"))
        // Nicht nachgerechnet, also keine Antwort darauf.
        #expect(result.objection.isEmpty)
    }

    @Test func explainsIllegalMoves() async throws {
        let http = FakeHTTP([calls([["d2d7", "d8d7", "a1a8"], ["Dxd8"], ["d2d8", "a8d8"]]), talk()])
        let result = try await coach(http).explain(facts(), playerElo: 1200)
        let body = await http.bodyText(1)
        #expect(body.contains("a1a8 ist hier nicht erlaubt"))
        #expect(body.contains("Dxd8 ist kein Zug"))
        #expect(result.ledger.variants == 1)
    }

    @Test func stopsCalculatingAfterThreeRounds() async throws {
        let http = FakeHTTP((1...3).map { calls([["d2d8", "a8d8"]], id: "toolu_\($0)") } + [talk()])
        let result = try await coach(http).explain(facts(), playerElo: 1200)
        #expect(result.ledger.rounds == 3)
        #expect((await http.body(2)["tool_choice"] as? [String: Any])?["type"] as? String == "auto")
        #expect((await http.body(3)["tool_choice"] as? [String: Any])?["type"] as? String == "none")
    }

    /// Was nach dem Zurückschlagen passiert, darf nur sagen, wer es nachgerechnet hat.
    @Test func demandsTheCalculationBehindTheObjection() async throws {
        let http = FakeHTTP([talk(), calls([["d2d8", "a8d8"]]), talk()])
        let result = try await coach(http).explain(facts(), playerElo: 1200)
        #expect(result.ledger.isCorrected && result.objection == objection)
        #expect(await http.bodyText(1).contains("Rechne zuerst nach"))
    }

    @Test func replacesWhatStaysWrong() async throws {
        let wrong = "Dein Läufer auf c3 war ungedeckt."
        let http = FakeHTTP([calls([["d2d8", "a8d8"]]), talk(wrong), talk(wrong)])
        let result = try await coach(http).explain(facts(), playerElo: 1200)
        #expect(result.cause == LocalCoach.mistake(facts()).problem.text)
        #expect(result.better == better)
        #expect(result.ledger.replaced == ["ursache"])
        #expect(await http.requests.count == 3)
    }

    @Test(arguments: [
        ("Schlag besser mit der Dame den Turm auf d8.", better, objection),
        (cause, "Besser wäre es gewesen, den König nach f1 zu ziehen.", objection),
        (cause, better, ""),
        (cause, "Besser war Dxd8, danach steht der König offen.", objection),
    ])
    func refusesAnswers(cause: String, better: String, objection: String) async throws {
        let http = FakeHTTP([calls([["d2d8", "a8d8"]]), talk(cause, better, objection), talk()])
        #expect(try await coach(http).explain(facts(), playerElo: 1200).ledger.isCorrected)
    }

    @Test func claimsMateOnlyWhereThereIsOne() async throws {
        let quiet = ChessGame(fen: ChessGame.standardFEN)!
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(30), pv: ["e2e4", "e7e5"], depth: 20)])
        let http = FakeHTTP([talk("", "Zieh den Bauern nach e4. Das setzt bald matt.", ""), talk("", "Zieh den Bauern nach e4. Er besetzt die Mitte.", "Dann ist er weg.")])
        let result = try await coach(http).tip(for: quiet, evaluation: evaluation, playerElo: 1200)
        #expect(result.better == "Zieh den Bauern nach e4. Er besetzt die Mitte.")
        // Niemand kann dort schlagen, also gibt es keinen Einwand zu beantworten.
        #expect(result.objection.isEmpty && result.cause.isEmpty)
    }

    @Test func passesOnOutages() async {
        let http = FakeHTTP([HTTPResponse(status: 529, body: Data())])
        await #expect(throws: CoachError.overloaded) { _ = try await coach(http).explain(facts(), playerElo: 1200) }
        let refusing = FakeHTTP([reply([], stop: "refusal")])
        await #expect(throws: CoachError.refused) { _ = try await coach(refusing).explain(facts(), playerElo: 1200) }
    }
}
