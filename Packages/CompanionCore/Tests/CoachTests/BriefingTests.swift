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

private struct LineAnalyzer: PositionAnalyzer {
    var line: EngineLine?
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        guard let line else { throw EngineError.failed("aus") }
        return PositionEvaluation(lines: [line])
    }
}

private func briefer(_ http: FakeHTTP, _ line: EngineLine? = EngineLine(score: .mate(1), pv: ["e1e8"], depth: 10)) -> ModelCoach {
    ModelCoach(model: ClaudeAPI(apiKey: { "sk-geheim" }, http: http), analyzer: LineAnalyzer(line: line))
}

private func talkReply(_ cause: String, _ better: String, _ objection: String) -> HTTPResponse {
    reply([["type": "text", "text": object(["ursache": cause, "besser": better, "einwand": objection])]])
}

private let cause = "Dein Gegner kann jetzt mit dem Turm deine Dame auf e3 schlagen."
private let better = "Du hättest besser mit der Dame den Turm auf e8 geschlagen. Das hätte das Matt auf der Grundreihe erzwungen."
private let objection = "Der andere Turm kann deine Dame schlagen. Dann schlägst du mit dem Turm auf e8 zurück, und das ist matt."

@Suite struct ObjectionTests {
    @Test func sacrificeInvitesTheQuestion() {
        #expect(Objection.capture(after: ChessMove(uci: "e3e8")!, in: position(sacrifice)) == ChessMove(uci: "d8e8"))
    }

    /// Ein Mensch schlägt zuerst mit der billigsten Figur zurück.
    @Test func cheapestPieceTakesFirst() {
        let game = position("3qk3/8/2p5/3p4/8/8/8/3RK3 w - - 0 1")
        #expect(Objection.capture(after: ChessMove(uci: "d1d5")!, in: game) == ChessMove(uci: "c6d5"))
    }

    @Test(arguments: [
        // Gleicher Tausch: Dame gegen Dame.
        ("3qk3/8/8/8/8/8/8/3QK3 w - - 0 1", "d1d8"),
        // Niemand kann zurückschlagen.
        ("4k3/8/8/3p4/8/8/8/3RK3 w - - 0 1", "d1d5"),
        // Gedeckt und nur von einer teureren Figur angegriffen.
        ("3qk3/8/8/8/8/2P5/8/1N2K3 w - - 0 1", "b1d2"),
        ("3qk3/8/8/8/8/2P5/8/4KB2 w - - 0 1", "f1b5"),
    ])
    func ordinaryMovesDoNot(fen: String, move: String) {
        #expect(Objection.capture(after: ChessMove(uci: move)!, in: position(fen)) == nil)
    }

    /// Dame und König können auf d7 schlagen. Den König holt niemand freiwillig nach vorn.
    @Test func kingTakesLast() {
        let game = position("8/3nk3/2q5/8/8/8/8/3RK3 w - - 0 1")
        #expect(Objection.capture(after: ChessMove(uci: "d1d7")!, in: game) == ChessMove(uci: "c6d7"))
    }

    /// Ein Matt in 11 Zügen sieht niemand, also soll auch der Coach nicht davon reden.
    @Test func distantMateIsJustWinning() {
        var facts = FactPack(player: .white, playerElo: 1000)
        var next = position(sacrifice)
        try! next.play(ChessMove(uci: "e3e8")!)
        try! next.play(ChessMove(uci: "d8e8")!)
        facts.addObjection(Objection(position: next, line: EngineLine(score: .mate(11), pv: ["h2h3"], depth: 10)))
        #expect(facts.text.contains("Danach: du stehst auf Gewinn."))
        #expect(!facts.text.contains("matt"))
    }

    /// Gefesselte Figuren schlagen nicht zurück.
    @Test func pinnedPieceCannotTake() {
        let game = position("4k3/4r3/8/6p1/8/8/4R3/4K1BN w - - 0 1")
        #expect(Objection.capture(after: ChessMove(uci: "g1c5")!, in: game) == nil)
    }
}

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
        #expect(briefing.objection?.annotation.arrows.map(\.tone) == [.bad, .good])
    }

    @Test func factsExplainTheObjection() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        _ = try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000)
        let body = await http.bodyText(0)
        #expect(body.contains("Einwand des Spielers gegen den besseren Zug: Danach schlägt der Gegner Dame e8 mit Turm d8."))
        #expect(body.contains("du: Turm e1 schlägt Turm e8 (Matt)"))
        #expect(body.contains("Bilanz samt den Zügen davor: du schlägst Turm, Turm; der Gegner schlägt Dame"))
        // Hier soll das Modell den Zug ja nennen.
        #expect(!body.contains("nicht verraten"))
    }

    @Test func wrongPartFallsBackAlone() async throws {
        let http = FakeHTTP([talkReply("Dein Springer auf e3 ist angegriffen.", better, objection)])
        let facts = missedSacrifice()
        let briefing = try await briefer(http).briefing(on: facts, playerElo: 1000)
        #expect(briefing.problem == LocalCoach.mistake(facts).problem)
        #expect(briefing.better.text == better)
        #expect(briefing.rejected.count == 1)
    }

    @Test func causeMustNotGiveTheMoveAway() async throws {
        let http = FakeHTTP([talkReply("Du hättest besser mit der Dame den Turm auf e8 geschlagen.", better, objection)])
        let facts = missedSacrifice()
        #expect(try await briefer(http).briefing(on: facts, playerElo: 1000).problem == LocalCoach.mistake(facts).problem)
    }

    @Test func betterMustNameTheMove() async throws {
        let http = FakeHTTP([talkReply(cause, "Du hättest besser den Turm nach d1 gezogen.", objection)])
        let facts = missedSacrifice()
        #expect(try await briefer(http).briefing(on: facts, playerElo: 1000).better == LocalCoach.mistake(facts).better)
    }

    /// Ohne belegte Antwort bietet die App die Frage gar nicht erst an.
    @Test func wrongObjectionDisappears() async throws {
        let http = FakeHTTP([talkReply(cause, better, "Dann gewinnst du den Läufer.")])
        #expect(try await briefer(http).briefing(on: missedSacrifice(), playerElo: 1000).objection == nil)
    }

    @Test func noEngineNoObjection() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let briefing = try await briefer(http, nil).briefing(on: missedSacrifice(), playerElo: 1000)
        #expect(briefing.objection == nil)
        #expect(briefing.better.text == better)
        #expect(await !http.bodyText(0).contains("Einwand des Spielers"))
    }

    /// Hält der Zug genauer Rechnung nicht stand, wäre jede Antwort auf den Einwand gelogen.
    @Test func unsoundSacrificeGetsNoAnswer() async throws {
        let http = FakeHTTP([talkReply(cause, better, objection)])
        let losing = EngineLine(score: .centipawns(-900), pv: ["h2h3"], depth: 10)
        #expect(try await briefer(http, losing).briefing(on: missedSacrifice(), playerElo: 1000).objection == nil)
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
        facts.addMistake(missedSacrifice(), keepsSecret: false)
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
