import ChessDomain
import EngineKit
import Testing
@testable import Coach

private func moves(_ text: String) -> [ChessMove] { text.split(separator: " ").compactMap { ChessMove(uci: String($0)) } }

private func situation(_ fen: String, _ move: String, before: Score, best: String, after: Score, reply: String, isShared: Bool = false) throws -> TalkSituation {
    let game = try #require(ChessGame(fen: fen))
    let facts = try #require(MoveFacts(before: game, move: ChessMove(uci: move)!, scoreBefore: before, scoreAfter: after, best: moves(best), reply: moves(reply)))
    return TalkSituation(facts, isShared: isShared)
}

private let backRank = "4rrk1/5ppp/1n6/1p6/8/1P5P/4QPP1/4R1K1 w - - 0 1"

@Suite struct ConversationTests {
    @Test func onlyApparentLossesRaiseADoubt() throws {
        let sacrifice = try situation(backRank, "e2b5", before: .centipawns(516), best: "e2e8 b6d7 e8e7", after: .centipawns(-507), reply: "e8e1 g1h2 e1e6")
        #expect(sacrifice.naiveReply?.move == ChessMove(uci: "f8e8"))
        // Ungeschlagen bleibt es ruhig: Niemand kann auf f1 zurückschlagen.
        let quiet = try situation(backRank, "e2b5", before: .centipawns(516), best: "e2f1 e8b8 f1b5", after: .centipawns(-507), reply: "e8e1 g1h2 e1e6")
        #expect(quiet.naiveReply == nil)
        let shared = try situation(backRank, "e2b5", before: .centipawns(516), best: "e2e8", after: .centipawns(-507), reply: "e8e1", isShared: true)
        #expect(shared.naiveReply == nil)
    }

    /// Hält der Zug das Zurückschlagen nicht aus, beruhigt der Coach niemanden.
    @Test func aRealLossIsNotExplainedAway() throws {
        var talk = try situation(backRank, "e2b5", before: .centipawns(516), best: "e2e8 b6d7 e8e7", after: .centipawns(-507), reply: "e8e1 g1h2 e1e6")
        let naive = try #require(talk.naiveReply)
        talk.objection = Objection(reply: naive.move, after: naive.after, score: .centipawns(-429), line: moves("e1d1 g8f8"))
        #expect(LocalCoach.script(for: talk).answers[.objection] == nil)
        talk.objection = Objection(reply: naive.move, after: naive.after, score: .mate(1), line: moves("e1e8"))
        #expect(LocalCoach.script(for: talk).answers[.objection]?.message.text.hasSuffix("Das ist matt.") == true)
    }

    /// „Du hättest den Turm schlagen können“ ist schon der Grund. Danach zählt nur noch, was neu ist.
    @Test func theReasonDoesNotRepeatTheCause() throws {
        let fen = "3r2k1/5ppp/8/8/8/8/3R1PPP/6K1 w - - 0 1"
        let talk = try situation(fen, "h2h3", before: .mate(1), best: "d2d8", after: .centipawns(-500), reply: "d8d2")
        #expect(LocalCoach.script(for: talk).problem.message.text == "Du hattest ein Matt in einem Zug auf dem Brett.")
        #expect(LocalCoach.script(for: talk).answers[.better]?.message.text.contains("matt") == false)
    }

    /// „Mit den richtigen Zügen“ lässt den Weg offen, danach darf man fragen.
    @Test func theWayToTheGainCanBeAsked() throws {
        // Turm nach a4 gibt Schach, hinter dem König steht die Dame.
        let talk = try situation("r5k1/5ppp/8/8/7Q/2K5/6PP/8 w - - 0 1", "c3d4", before: .centipawns(400), best: "h4f4",
                                 after: .centipawns(-400), reply: "a8a4 d4c3 a4h4")
        #expect(talk.allows(.refutation) && !talk.allows(.refutation, knowsReply: true))
        #expect(talk.text(of: .refutation, after: nil) == "Wie macht er das?")
        #expect(LocalCoach.script(for: talk).answers[.refutation]?.message.text
            == "Er kann den Turm nach a4 ziehen und gibt damit Schach. Ziehst du den König nach c3, kann er mit dem Turm die Dame auf h4 schlagen.")
        #expect(talk.text(of: .better, after: .refutation) == "Und was wäre besser?")
    }

    @Test func answersDropWhatWasSaid() {
        let answer = CoachAnswer(CoachMessage(text: "Das ist neu. Das ist alt.\n\nDas auch."), on: .empty)
        #expect(answer.adding(to: ["Das ist alt."])?.message.text == "Das ist neu.\n\nDas auch.")
        #expect(answer.adding(to: ["Das ist neu. Das ist alt.", "Das auch."]) == nil)
    }

    @Test func noQuestionLeadsBack() {
        var seen: Set<TalkQuestion> = [], open = TalkQuestion.following(nil)
        while let question = open.first {
            #expect(seen.insert(question).inserted)
            open = TalkQuestion.following(question)
        }
        #expect(seen.count == 4)
    }
}
