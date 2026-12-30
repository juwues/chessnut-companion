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
private let missed = MoveFacts(before: position(sacrifice), move: ChessMove(uci: "h2h3")!, scoreBefore: .mate(2), scoreAfter: .centipawns(-400),
                               best: line("e3e8 d8e8 e1e8"), reply: line("e8e3 e1e3"))!

private func study(_ facts: MoveFacts) -> Study {
    var study = Study(facts)
    study.retaliation = .init(move: line("d8e8")[0], line: line("e1e8"), score: .mate(1))
    return study
}

private let clear = TalkSituation(missed, study: study(missed))

/// 1. e4 e5 2. h4: schlecht, ohne dass gleich etwas verloren geht.
private let vague = TalkSituation(MoveFacts(before: opening(), move: ChessMove(uci: "h2h4")!, scoreBefore: .centipawns(30), scoreAfter: .centipawns(-150),
                                            best: line("g1f3 b8c6 f1b5"), reply: line("d7d5"))!)

private func talkReply(_ fields: [String: String]) -> HTTPResponse {
    let all = ["ursache", "weg", "besser", "einwand", "weiter"].reduce(into: [:]) { $0[$1] = fields[$1] ?? "" }
    return reply([["type": "text", "text": object(all)]])
}

private func write(_ http: FakeHTTP, _ situation: TalkSituation) async throws -> ConversationScript {
    try await coach(http).script(for: situation, from: LocalCoach.script(for: situation), playerElo: 1000)
}

private func content(_ http: FakeHTTP) async -> String {
    ((await http.body(0)["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
}

private let better = "Du hättest besser mit der Dame den Turm auf e8 geschlagen. Das hätte das Matt auf der Grundreihe erzwungen."
private let objection = "Dann schlägst du mit deinem Turm auf e8 zurück, und das ist matt."

@Suite struct WriterTests {
    @Test func oneRequestAnswersEveryQuestion() async throws {
        let http = FakeHTTP([talkReply(["besser": better, "einwand": objection])])
        let script = try await write(http, clear), local = LocalCoach.script(for: clear)
        #expect(await http.requests.count == 1)
        #expect(script.answers[.better]?.message.text == better)
        #expect(script.answers[.objection]?.message.text == objection)
        // Pfeile und Stellung kommen aus der Engine, nicht vom Modell.
        #expect(script.answers[.better]?.message.annotation == local.answers[.better]?.message.annotation)
        #expect(script.answers[.objection]?.placement == local.answers[.objection]?.placement)
        #expect(script.problem == local.problem && script.explanation == nil, "Was schon dasteht, bleibt stehen")
    }

    /// Gefragt wird nur nach dem, was der Spieler auch fragen kann, jeweils mit dem gesicherten Befund.
    @Test func factsNameQuestionsAndFindings() async throws {
        let http = FakeHTTP([talkReply(["besser": better, "einwand": objection])])
        _ = try await write(http, clear)
        let facts = await content(http)
        #expect(facts.contains("Schon gelesen: \(LocalCoach.script(for: clear).problem.message.text)"))
        #expect(facts.contains("- besser: „Was wäre besser?“ Gesichert: "))
        #expect(facts.contains("- einwand: „Und wenn er zurückschlägt?“ Gesichert: Schlägt dein Gegner die Dame mit"))
        #expect(!facts.contains("- ursache:") && !facts.contains("- weiter:"))
        #expect(facts.contains("Einwand des Spielers gegen den besten Zug: Danach schlägt der Gegner Dame e8 mit Turm d8."))
        #expect(facts.contains("du: Turm e1 schlägt Turm e8 (Matt)"))
        #expect(facts.contains("Bilanz samt dem Zug davor: du schlägst Turm, Turm; der Gegner schlägt Dame"))
        // Hier soll das Modell den Zug ja nennen.
        #expect(!facts.contains("nicht verraten"))
    }

    @Test(arguments: [
        "Du hättest besser den Turm nach d1 gezogen.",
        "Du hättest mit der Dame auf e8 schlagen und den Springer gewinnen können.",
        "Dxe8 war stark.",
        "Du hättest besser mit der Dame den Turm auf e8 geschlagen. Das",
        "",
    ])
    func aWrongPartFallsBackAlone(text: String) async throws {
        let script = try await write(FakeHTTP([talkReply(["besser": text, "einwand": objection])]), clear)
        #expect(script.answers[.better] == LocalCoach.script(for: clear).answers[.better])
        #expect(script.answers[.objection]?.message.text == objection)
    }

    @Test func aWrongObjectionFallsBack() async throws {
        let script = try await write(FakeHTTP([talkReply(["besser": better, "einwand": "Dann gewinnst du den Läufer."])]), clear)
        #expect(script.answers[.objection] == LocalCoach.script(for: clear).answers[.objection])
    }

    @Test func aGeneralCauseGetsExplained() async throws {
        #expect(!vague.talk.isConcrete)
        let cause = "Der Bauer hilft dir am Rand nicht, um die Mitte zu kämpfen."
        let http = FakeHTTP([talkReply(["ursache": cause])])
        let script = try await write(http, vague)
        #expect(script.explanation?.text == cause)
        #expect(script.problem == LocalCoach.script(for: vague).problem)
        #expect(await content(http).contains("- ursache: „Was genau war an meinem Zug schwach?“"))
    }

    /// Danach kann der Spieler noch fragen, was besser wäre.
    @Test(arguments: ["Du hättest besser den Springer nach f3 gezogen.", "Nach Dh4 bist du verloren.", ""])
    func theCauseKeepsTheMoveSecret(text: String) async throws {
        #expect(try await write(FakeHTTP([talkReply(["ursache": text])]), vague).explanation == nil)
    }

    @Test func outageReachesTheCaller() async throws {
        await #expect(throws: CoachError.overloaded) { try await write(FakeHTTP([HTTPResponse(status: 529, body: Data())]), clear) }
    }

    @Test func aHintAnswersTheDoubtToo() async throws {
        let solution = "Schlag mit der Dame den Turm auf e8. Danach kann dein Gegner das Matt nicht mehr verhindern."
        let idea = "Der König deines Gegners hat hinter seinen Bauern kein Feld zum Ausweichen."
        let http = FakeHTTP([reply([["type": "text", "text": object(["idee": idea, "loesung": solution, "einwand": objection])]])])
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .mate(2), pv: ["e3e8", "d8e8", "e1e8"], depth: 12)])
        let game = position(sacrifice), study = study(missed)
        let found = LocalCoach.hints(for: game, evaluation: evaluation, study: study)
        let local = HintScript(set: found.set, objection: found.objection)
        #expect(local.objection != nil)
        let script = try await coach(http).hints(for: game, evaluation: evaluation, study: study, from: local, playerElo: 1000)
        #expect(script.set.question == local.set.question)
        #expect(script.set.idea.text == idea)
        #expect(script.set.solution.text == solution)
        #expect(script.objection?.text == objection)
        #expect(await content(http).contains("- einwand: „Und wenn er zurückschlägt?“"))
    }
}

@Suite struct LineClaimTests {
    private func claims(_ facts: FactPack) -> Claims { Claims(facts.positions, player: facts.player, line: facts.line) }

    /// Dieselben Fakten, wie sie das Modell zum Damenopfer bekommt.
    private var mate: Claims {
        var facts = FactPack(player: .white, playerElo: 1000)
        facts.addMistake(missed, keepsSecret: false)
        return claims(facts)
    }

    /// Ohne Matt in den Varianten: Weiß tauscht nur Springer gegen Läufer.
    private var quiet: Claims {
        var facts = FactPack(player: .white, playerElo: 1000)
        let game = position("4k3/3p4/2b5/8/3N4/8/8/4K3 w - - 0 1")
        facts.addPosition(game)
        facts.addCandidates(PositionEvaluation(lines: [EngineLine(score: .centipawns(20), pv: ["d4c6", "d7c6"], depth: 9)]), in: game)
        return claims(facts)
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

    @Test(arguments: ["Dein Gegner kann jetzt mit dem Turm deine Dame auf e3 schlagen.", better, "Deine Dame schlägt den Turm, und dein Gegner ist matt."])
    func rightWithMate(text: String) { #expect(mate.errors(in: text) == []) }
}
