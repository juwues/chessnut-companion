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

    // MARK: - Bestätigung

    /// Was der Coach zu `move` sagt, nachdem er den ersten Zug besprochen und den besseren genannt hat.
    private func praise(_ move: String, _ score: Score, reply: String, after talk: TalkSituation) throws -> String? {
        let retry = try #require(MoveFacts(before: talk.facts.before, move: ChessMove(uci: move)!, scoreBefore: talk.facts.scoreBefore, scoreAfter: score,
                                           best: talk.facts.best, reply: moves(reply)))
        return LocalCoach.reaction(to: retry, after: TalkMemory(talk, asked: [.better]))?.text
    }

    /// Die Dame ist angegriffen und deckt zugleich b2. Nach g4 ist nur die Dame gerettet, der Bauer fällt.
    private func pawnLeftBehind() throws -> TalkSituation {
        try situation("1r1r2k1/5ppp/8/8/3Q4/7P/1P3PP1/6K1 w - - 0 1", "d4g4", before: .centipawns(0), best: "d4c3 d8c8 c3d4 c8d8 d4c3",
                      after: .centipawns(-250), reply: "b8b2 g4a4 h7h6")
    }

    @Test func praiseComesBackToTheWarning() throws {
        let talk = try pawnLeftBehind()
        #expect(LocalCoach.script(for: talk).problem.message.text.contains("deinen Bauern auf b2"))
        #expect(try praise("d4c3", .centipawns(0), reply: "d8c8 c3d4 c8d8 d4c3", after: talk)
            == "Genau. So rettest du nicht nur deine Dame, sondern auch deinen Bauern auf b2.")
    }

    /// Fällt der Bauer trotzdem, behauptet der Coach nichts anderes. Dass die Dame in Sicherheit ist, hatte schon der erste Zug geschafft.
    @Test func praiseClaimsNothingUnproven() throws {
        let talk = try pawnLeftBehind()
        #expect(try praise("d4a4", .centipawns(-10), reply: "b8b2 a4a5 d8e8", after: talk) == "Das ist genauso gut. So bleibt die Partie offen.")
        // Die Variante schweigt dazu, aber der Bauer steht weiter zum Schlagen da.
        #expect(try praise("d4a4", .centipawns(-10), reply: "h7h6 a4a5 d8e8", after: talk) == "Das ist genauso gut. So bleibt die Partie offen.")
    }

    /// Gezogen hatte der Bauer selbst: Das Feld, auf dem er jetzt steht, kam im Gespräch nie vor.
    @Test func praiseNamesNoUnknownSquare() throws {
        let talk = try situation("6k1/5ppp/8/n7/8/8/2P2PPP/6K1 w - - 0 1", "c2c4", before: .centipawns(-200), best: "g1f1 a5c4 f1e2",
                                 after: .centipawns(-500), reply: "a5c4 g1f1 c4d6")
        #expect(try praise("g1f1", .centipawns(-200), reply: "a5c4 f1e2", after: talk) == "Genau. So verlierst du deinen Bauern nicht.")
    }

    /// Blieb die Ursache allgemein, ging es um die Figur, die der bessere Zug deckt.
    @Test func praiseComesBackToTheCover() throws {
        let talk = try situation("6k1/5ppp/3r4/8/3P3N/8/5PPP/3R2K1 w - - 0 30", "h2h3", before: .centipawns(150), best: "h4f3 g7g6 g1f1",
                                 after: .centipawns(0), reply: "g7g6 g1f1 g8g7")
        #expect(talk.talk.better.text.hasSuffix("Damit hättest du deinen Bauern auf d4 gedeckt."))
        #expect(try praise("h4f3", .centipawns(150), reply: "g7g6 g1f1", after: talk) == "Genau. Jetzt ist dein Bauer auf d4 gedeckt.")
        #expect(try praise("g1f1", .centipawns(140), reply: "g7g6 f1e2", after: talk)?.contains("gedeckt") == false)
    }

    /// Den Springer hätte auch der erste Zug geschlagen, dafür gibt es kein Lob.
    @Test func praiseNamesTheRightTaker() throws {
        let talk = try situation("6k1/5ppp/4p3/3n4/4P3/8/5PPP/3Q2K1 w - - 0 30", "d1d5", before: .centipawns(900), best: "e4d5 e6d5 d1d5",
                                 after: .centipawns(-100), reply: "e6d5 e4d5 g8f8")
        #expect(try praise("e4d5", .centipawns(900), reply: "e6d5 d1d5", after: talk) == "Genau. Diesmal schlägst du mit der richtigen Figur.")
    }

    /// Der Bauer war nur sicher, weil erst das Schach dran war. Versperrt hatte die Dame nichts.
    @Test func aCheckIsNoBarrier() throws {
        let talk = try situation("1r1r2k1/7p/8/8/3Q4/7P/1P3PP1/6K1 w - - 0 1", "d4h4", before: .centipawns(430), best: "d4c4 g8h8 c4c3 h8g8",
                                 after: .centipawns(100), reply: "b8b2 h4g4 g8h8")
        #expect(talk.talk.better.text.contains("Damit hättest du Schach gegeben. Deinen Bauern hätte dein Gegner dann nicht gleich schlagen können."))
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
