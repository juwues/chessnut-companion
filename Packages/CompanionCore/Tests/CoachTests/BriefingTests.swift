import Analysis
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import Coach

private func line(_ uci: String) -> [ChessMove] { uci.split(separator: " ").map { ChessMove(uci: String($0))! } }
private func position(_ fen: String) -> ChessGame { ChessGame(fen: fen)! }

/// Weiß gibt auf e8 die Dame für einen Turm. Schlägt der andere Turm zurück, ist es matt.
private let sacrifice = "3rr1k1/5ppp/8/8/8/4Q3/5PPP/4R1K1 w - - 0 1"

/// Statt des Opfers ein Bauernzug, danach fällt die Dame.
private func missedSacrifice() -> MoveFacts {
    MoveFacts(before: position(sacrifice), move: ChessMove(uci: "h2h3")!, scoreBefore: .mate(2), scoreAfter: .centipawns(-400),
              best: line("e3e8 d8e8 e1e8"), reply: line("e8e3 e1e3"))!
}

/// Antwortet je Stellung. Was fehlt, gilt als Ausfall.
private struct LineAnalyzer: PositionAnalyzer {
    var lines: [String: EngineLine]
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        guard let line = lines[Self.board(position)] else { throw EngineError.failed("aus") }
        return PositionEvaluation(lines: [line])
    }

    static func board(_ position: EnginePosition) -> String {
        let game = try? ChessGame(startFEN: position.startFEN, moves: position.moves.compactMap(ChessMove.init(uci:)))
        return game.map { String($0.fen.split(separator: " ")[0]) } ?? ""
    }
}

private func analyzer(afterTaking: EngineLine = EngineLine(score: .mate(1), pv: ["e1e8"], depth: 10)) -> LineAnalyzer {
    func after(_ moves: String) -> String {
        var game = position(sacrifice)
        for move in line(moves) { try! game.play(move) }
        return String(game.fen.split(separator: " ")[0])
    }
    return LineAnalyzer(lines: [
        after("e3e8"): EngineLine(score: .mate(-1), pv: ["d8e8", "e1e8"], depth: 10),
        after("h2h3"): EngineLine(score: .centipawns(400), pv: ["e8e3", "e1e3"], depth: 10),
        after("e3e8 d8e8"): afterTaking,
    ])
}

private func briefer(_ http: FakeHTTP, _ analyzer: LineAnalyzer = analyzer()) -> ModelCoach {
    ModelCoach(model: ClaudeAPI(apiKey: { "sk-geheim" }, http: http), analyzer: analyzer)
}

/// So klingt dieselbe Lage ohne Modell.
private func spare() async -> CoachBriefing {
    let facts = missedSacrifice()
    return CoachBriefing(facts, study: await Study.of(facts, engine: analyzer()))
}

private func talkReply(_ cause: String, _ better: String, _ objection: String) -> HTTPResponse {
    reply([["type": "text", "text": object(["ursache": cause, "besser": better, "einwand": objection])]])
}

private let cause = "Dein Gegner kann jetzt mit dem Turm deine Dame auf e3 schlagen."
private let better = "Du hättest besser mit der Dame den Turm auf e8 geschlagen. Das hätte das Matt auf der Grundreihe erzwungen."
private let objection = "Der andere Turm kann deine Dame schlagen. Dann schlägst du mit dem Turm auf e8 zurück, und das ist matt."

@Suite struct BriefingTests {
    @Test func oneRequestAnswersAllThreeQuestions() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let briefing = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(briefing.problem?.text == cause)
        #expect(briefing.better.text == better)
        #expect(briefing.objection?.text == objection)
        #expect(briefing.rejected.isEmpty)
        #expect(await http.requests.count == 1)
        // Pfeile kommen aus der Engine, nicht vom Modell.
        #expect(briefing.better.annotation.arrows.first?.to == Square("e8"))
        #expect(briefing.objection?.annotation.arrows.first?.to == Square("e8"))
    }

    @Test func factsExplainTheObjection() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        _ = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        let body = await http.bodyText(0)
        #expect(body.contains("Einwand des Spielers gegen den besten Zug: Danach schlägt der Gegner Dame e8 mit Turm d8."))
        #expect(body.contains("du: Turm e1 schlägt Turm e8 (Matt)"))
        #expect(body.contains("Bilanz samt dem Zug davor: du schlägst Turm, Turm; der Gegner schlägt Dame"))
        #expect(body.contains("Gesicherte Antwort: Schlägt dein Gegner die Dame mit"))
        // Hier soll das Modell den Zug ja nennen.
        #expect(!body.contains("nicht verraten"))
    }

    @Test func wrongPartFallsBackAlone() async throws {
        let http = FakeHTTP([talkReply("Dein Springer auf e3 ist angegriffen.", better, objection)])
        let briefing = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(await briefing.problem == spare().problem)
        #expect(briefing.better.text == better)
        #expect(briefing.rejected.count == 1)
    }

    @Test func causeMustNotGiveTheMoveAway() async throws {
        let http = FakeHTTP([talkReply("Du hättest besser mit der Dame den Turm auf e8 geschlagen.", better, objection)])
        let briefing = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(await briefing.problem == spare().problem)
    }

    @Test func betterMustNameTheMove() async throws {
        let http = FakeHTTP([talkReply(cause, "Du hättest besser den Turm nach d1 gezogen.", objection)])
        let briefing = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(await briefing.better == spare().better)
    }

    /// Die Antwort auf den Einwand hat die App auch ohne Modell.
    @Test func wrongObjectionFallsBack() async throws {
        let http = FakeHTTP([talkReply(cause, better, "Dann gewinnst du den Läufer.")])
        let briefing = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(briefing.objection != nil)
        #expect(await briefing.objection == spare().objection)
    }

    @Test func noEngineNoObjection() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let briefing = try await briefer(http, LineAnalyzer(lines: [:])).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(briefing.objection == nil)
        #expect(briefing.better.text == better)
        #expect(await !http.bodyText(0).contains("Einwand des Spielers"))
    }

    /// Hält der Zug genauer Rechnung nicht stand, wäre jede Antwort auf den Einwand gelogen.
    @Test func unsoundSacrificeGetsNoAnswer() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let losing = analyzer(afterTaking: EngineLine(score: .centipawns(-900), pv: ["h2h3"], depth: 10))
        #expect(try await briefer(http, losing).briefing(on: missedSacrifice(), playerElo: 1000).objection == nil)
    }

    /// Hält der erste Fund nicht stand, sprechen Fakten und Antwort vom nachgerechneten Zug.
    @Test func checkedMoveReplacesTheFirstFind() async throws {
        let mistaken = MoveFacts(before: position(sacrifice), move: ChessMove(uci: "h2h3")!, scoreBefore: .centipawns(600), scoreAfter: .centipawns(-400),
                                 best: line("e3a7"), reply: line("e8e1"))!
        var engine = analyzer()
        var refuted = position(sacrifice)
        try refuted.play(ChessMove(uci: "e3a7")!)
        engine.lines[String(refuted.fen.split(separator: " ")[0])] = EngineLine(score: .mate(1), pv: ["e8e1"], depth: 10)
        engine.lines[String(position(sacrifice).fen.split(separator: " ")[0])] = EngineLine(score: .mate(2), pv: ["e3e8", "d8e8", "e1e8"], depth: 10)
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let briefing = try await briefer(http, engine).briefing(on: mistaken, playerElo: 1000)
        #expect(briefing.better.text == better)
        #expect(await http.bodyText(0).contains("Besser gewesen wäre: Dame e3 schlägt Turm e8"))
    }

    @Test func outageReachesTheCaller() async throws {
        await #expect(throws: CoachError.overloaded) {
            try await briefer(FakeHTTP([HTTPResponse(status: 529, body: Data())])).briefing(on: missedSacrifice(), playerElo: 1000)
        }
    }

    @Test func hintAnswersTheObjectionToo() async throws {
        let solution = "Schlag mit der Dame den Turm auf e8. Danach kann dein Gegner das Matt nicht mehr verhindern."
        let http = FakeHTTP([reply([["type": "text", "text": object([
            "idee": "Der König deines Gegners hat hinter seinen Bauern kein Feld zum Ausweichen.", "loesung": solution, "einwand": objection])]])])
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .mate(2), pv: ["e3e8", "d8e8", "e1e8"], depth: 12)])
        let briefing = try await briefer(http).briefing(for: position(sacrifice), evaluation: evaluation, playerElo: 1000)
        #expect(briefing.problem == nil)
        #expect(briefing.better.text == solution)
        #expect(briefing.objection?.text == objection)
        #expect(briefing.rejected.isEmpty)
    }
}

@Suite struct LineClaimTests {
    /// Dieselben Fakten, wie sie das Modell zum Damenopfer bekommt.
    private var facts: FactPack {
        var facts = FactPack(player: .white, playerElo: 1000)
        facts.addMistake(missedSacrifice(), talk: LocalCoach.mistake(missedSacrifice()))
        return facts
    }

    /// Ohne Matt in den Varianten: Weiß tauscht nur Springer gegen Läufer.
    private var quiet: FactPack {
        var facts = FactPack(player: .white, playerElo: 1000)
        let game = position("4k3/3p4/2b5/8/3N4/8/8/4K3 w - - 0 1")
        facts.addPosition(game)
        facts.addCandidates(PositionEvaluation(lines: [EngineLine(score: .centipawns(20), pv: ["d4c6", "d7c6"], depth: 9)]), in: game)
        return facts
    }

    @Test(arguments: [
        "Danach setzt du matt.",
        "Damit gewinnst du die Dame.",
        "Dein Gegner verliert dabei seinen Turm.",
        "Du kannst mit dem König den Läufer schlagen.",
        "Dein Zug gibt Schach.",
        "Der Läufer deines Gegners auf d4 steht gut.",
        "Sein Springer auf d4 ist stark.",
    ])
    func wrong(text: String) { #expect(!quiet.errors(in: text).isEmpty) }

    @Test(arguments: [
        "Du kannst mit dem Springer den Läufer auf c6 schlagen.",
        "Mit dem Springer gewinnst du den Läufer, dafür bekommt dein Gegner den Springer.",
        "Der Läufer deines Gegners auf c6 ist gedeckt.",
        "Dann schlägt sein Bauer zurück und schützt den König.",
        "Du gewinnst Zeit, weil er den Turm nicht hat.",
        "Schlag vor, wo die Figuren hingehören.",
        "Dein Springer ist für einen Tausch gegen den Turm zu schade: Er kann den Läufer schlagen.",
    ])
    func right(text: String) { #expect(quiet.errors(in: text) == []) }

    @Test(arguments: [cause, better, "Deine Dame schlägt den Turm, und dein Gegner ist matt."])
    func rightWithMate(text: String) { #expect(facts.errors(in: text) == []) }
}
