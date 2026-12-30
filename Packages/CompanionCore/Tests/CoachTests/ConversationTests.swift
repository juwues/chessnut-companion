import ChessDomain
import EngineKit
import Testing
@testable import Coach

private func moves(_ text: String) -> [ChessMove] { text.split(separator: " ").compactMap { ChessMove(uci: String($0)) } }

private func situation(_ fen: String, _ move: String, before: Score, best: String, after: Score, reply: String,
                       retaliation: (String, Score)? = nil, isShared: Bool = false) throws -> TalkSituation {
    let game = try #require(ChessGame(fen: fen))
    let facts = try #require(MoveFacts(before: game, move: ChessMove(uci: move)!, scoreBefore: before, scoreAfter: after, best: moves(best), reply: moves(reply)))
    var study = Study(facts)
    study.retaliation = retaliation.map { .init(move: moves($0.0)[0], line: Array(moves($0.0).dropFirst()), score: $0.1) }
    return TalkSituation(facts, isShared: isShared, study: study)
}

private let backRank = "4rrk1/5ppp/1n6/1p6/8/1P5P/4QPP1/4R1K1 w - - 0 1"

@Suite struct ConversationTests {
    /// Hält der Zug das Zurückschlagen nicht aus, beruhigt der Coach niemanden. Zu zweit liest der Gegner mit.
    @Test func onlySoundOffersAnswerTheDoubt() throws {
        func offer(_ retaliation: (String, Score)?, isShared: Bool = false) throws -> TalkSituation {
            try situation(backRank, "e2b5", before: .centipawns(516), best: "e2e8 b6d7 e8e7", after: .centipawns(-507), reply: "e8e1 g1h2 e1e6",
                          retaliation: retaliation, isShared: isShared)
        }
        let sound = try offer(("f8e8 e1e8", .mate(1)))
        #expect(sound.allows(.objection) && sound.text(of: .objection, after: .better) == "Und wenn er zurückschlägt?")
        #expect(LocalCoach.script(for: sound).answers[.objection]?.message.text == "Schlägt dein Gegner die Dame mit dem Turm, setzt du mit deinem Turm auf e8 matt.")
        #expect(LocalCoach.script(for: sound).answers[.objection]?.placement[Square("e8")!] == Piece(.black, .rook))
        for talk in try [offer(("f8e8 e1d1 g8f8", .centipawns(-429))), offer(nil)] {
            #expect(!talk.allows(.objection) && LocalCoach.script(for: talk).answers[.objection] == nil)
        }
        let shared = try offer(("f8e8 e1e8", .mate(1)), isShared: true)
        #expect(!shared.allows(.objection))
    }

    /// Nennt die Ursache den Weg, bleibt nur „Was wäre besser?“. Lässt sie ihn offen, darf man fragen.
    @Test func onlyAnOpenWayCanBeAsked() throws {
        // Turm nach a4 gibt Schach, hinter dem König steht die Dame.
        let told = try situation("r5k1/5ppp/8/8/7Q/2K5/6PP/8 w - - 0 1", "c3d4", before: .centipawns(400), best: "h4f4",
                                 after: .centipawns(-400), reply: "a8a4 d4c3 a4h4")
        #expect(!told.allows(.refutation))
        #expect(LocalCoach.script(for: told).problem.message.text.contains("mit dem Turm auf a4 Schach"))
        let mate = try situation("r5k1/5ppp/8/8/8/8/2N2PPP/6K1 w - - 0 1", "c2d4", before: .centipawns(0), best: "g2g3", after: .mate(-1), reply: "a8a1")
        #expect(mate.allows(.refutation) && !mate.allows(.refutation, knowsReply: true))
        #expect(mate.text(of: .refutation, after: nil) == "Wie macht er das?")
        #expect(LocalCoach.script(for: mate).answers[.refutation]?.message.text == "Er kann den Turm nach a1 ziehen. Das ist matt.")
        #expect(mate.text(of: .better, after: .refutation) == "Und was wäre besser?")
    }

    @Test func answersDropWhatWasSaid() {
        let answer = CoachAnswer(CoachMessage(text: "Das ist neu. Das ist alt.\n\nDas auch."), on: .empty)
        #expect(answer.adding(to: ["Das ist alt."])?.message.text == "Das ist neu.\n\nDas auch.")
        #expect(answer.adding(to: ["Das ist neu. Das ist alt.", "Das auch."]) == nil)
    }

    @Test func noQuestionLeadsBack() {
        var seen: Set<TalkQuestion> = []
        func follow(_ path: [TalkQuestion]) {
            for question in TalkQuestion.following(path.last) {
                #expect(!path.contains(question))
                seen.insert(question)
                if path.count < 5 { follow(path + [question]) }
            }
        }
        follow([])
        #expect(seen.count == 4)
    }
}
