import ChessDomain
import EngineKit
import Testing
@testable import Coach

private func line(_ uci: String) -> [ChessMove] { uci.split(separator: " ").map { ChessMove(uci: String($0))! } }
private func position(_ fen: String) -> ChessGame { ChessGame(fen: fen)! }

/// Antwortet nach Stellung (erstes FEN-Feld) und zählt die Anfragen.
private actor Script: PositionAnalyzer {
    private(set) var asked: [SearchLimit] = []
    private let answers: [String: (String, Score)]
    init(_ answers: [String: (String, Score)]) { self.answers = answers }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        asked.append(limit)
        let key = String(position.startFEN.split(separator: " ")[0]) + position.moves.map { " \($0)" }.joined()
        // Tiefer gerechnet gilt ein eigener Eintrag, falls es ihn gibt.
        guard let found = (limit.nodes ?? 0) > 400_000 ? answers["tief " + key] ?? answers[key] : answers[key] else { throw EngineError.failed(key) }
        return PositionEvaluation(lines: [EngineLine(score: found.1, pv: found.0.split(separator: " ").map(String.init), depth: 15)])
    }
}

@Suite struct ObjectionTests {
    private func objection(_ fen: String, _ best: String, _ reply: String, _ then: String, _ score: Score, before: Score = .centipawns(400)) -> String? {
        var study = Study(best: line(best), bestScore: before)
        study.retaliation = .init(move: line(reply)[0], line: line(then), score: score)
        return LocalCoach.objection(study, in: position(fen))?.text
    }

    @Test func queenOfferedForBackRankMate() {
        // Die Dame nimmt den Turm, das Zurückschlagen räumt die Grundreihe.
        #expect(objection("3rr1k1/5ppp/8/8/8/8/3Q1PPP/3R2K1 w - - 0 1", "d2d8", "e8d8", "d1d8", .mate(1))
            == "Schlägt dein Gegner die Dame mit dem Turm, setzt du mit deinem Turm auf d8 matt.")
    }

    @Test func offeredPieceComesBackWithInterest() {
        // Springeropfer, danach Gabel mit Schach und Rückgewinn.
        let text = objection("r3k3/2p5/8/3N4/8/8/8/2R1K3 w - - 0 1", "d5c7", "e8d7", "c7a8", .centipawns(500))
        #expect(text == nil, "Wer nicht zurückschlägt, wirft die Frage nicht auf")
        #expect(objection("3q3k/6p1/7p/6N1/8/8/6PP/3R3K w - - 0 1", "g5f7", "h8h7", "f7d8", .centipawns(500)) == nil)
    }

    @Test func gainIsNamedWithItsPrice() {
        #expect(objection("3q2k1/5p1p/8/8/2B5/8/6PP/3Q3K w - - 0 1", "c4f7", "g8f7", "d1d8", .centipawns(600))
            == "Schlägt dein Gegner den Läufer mit dem König, schlägst du mit deiner Dame die Dame auf d8. Unterm Strich bekommst du eine Dame und einen Bauern für einen Läufer.")
    }

    @Test func refutedMoveHasNoAnswer() {
        #expect(objection("3q2k1/5p1p/8/8/2B5/8/6PP/3Q3K w - - 0 1", "c4f7", "g8f7", "d1d8", .centipawns(-300)) == nil)
    }
}

@Suite struct NaturalCaptureTests {
    private func natural(_ fen: String, _ move: String) -> String? {
        let game = position(fen)
        var after = game
        try! after.play(line(move)[0])
        return Study.natural(line(move)[0], in: game, after: after)?.uci
    }

    @Test func cheapestPieceTakes() {
        // Bauer und Dame können schlagen, ein Mensch sieht zuerst den Bauern.
        #expect(natural("3qk3/2p5/8/8/8/5N2/8/4K3 w - - 0 1", "f3d4") == "d8d4")
        #expect(natural("3qk3/2p5/8/8/4N3/8/8/4K3 w - - 0 1", "e4d6") == "c7d6")
    }

    @Test func fairTradeRaisesNoQuestion() {
        #expect(natural("4k3/2p5/3n4/8/4N3/8/8/4K3 w - - 0 1", "e4d6") == nil)
        #expect(natural("4k3/7p/8/8/4N3/8/8/4K3 w - - 0 1", "e4f6") == nil)
    }
}

@Suite struct StudyTalkTests {
    private func talk(_ fen: String, _ move: String, best: String, reply: String, retry: (String, String)? = nil,
                      _ before: Score = .centipawns(20), _ after: Score = .centipawns(-400)) -> LocalCoach.MistakeTalk {
        let facts = MoveFacts(before: position(fen), move: line(move)[0], scoreBefore: before, scoreAfter: after, best: line(best), reply: line(reply))!
        var study = Study(best: line(best), bestScore: before, reply: line(reply))
        study.retry = retry.map { .init(move: line($0.0)[0], line: line($0.1), score: before) }
        return LocalCoach.mistake(facts, study: study)
    }

    /// Früher stand hier: „Jetzt kann dein Gegner mit den richtigen Zügen deine Dame gewinnen.“
    @Test func lossNamesTheWay() {
        let result = talk("7k/6pp/8/3n4/r7/7Q/5K1P/8 w - - 0 1", "f2f1", best: "f2g3", reply: "a4a1 f1e2 d5f4 e2d2 f4h3",
                          retry: ("a4a3", "g3h4 h8g8"), .centipawns(200), .centipawns(-500))
        #expect(result.problem.text == "Jetzt kann dein Gegner mit dem Turm auf a1 Schach geben. Dann gibt er mit dem Springer auf f4 Schach und greift zugleich deine Dame auf h3 an. "
            + "Danach schlägt er mit dem Springer deine Dame auf h3.")
        #expect(result.better.text.hasSuffix("Gibt dein Gegner dann mit dem Turm auf a3 Schach, ziehst du den König nach h4."))
    }

    @Test func badTradeNamesThePrice() {
        let result = talk("4k3/3p4/2p5/8/3N4/8/7P/4K3 w - - 0 1", "d4c6", best: "d4f5", reply: "d7c6 h2h3", .centipawns(200), .centipawns(-200))
        #expect(result.problem.text == "Jetzt kann dein Gegner mit dem Bauern deinen Springer auf c6 schlagen. Für deinen Springer bekommst du nur einen Bauern.")
    }

    @Test func missedChanceIsNotRepeated() {
        let result = talk("4k3/8/8/3r4/8/4N3/7P/4K3 w - - 0 1", "h2h3", best: "e3d5", reply: "d5d3", .centipawns(500), .centipawns(-200))
        #expect(result.problem.text == "Du hast eine Chance ausgelassen: Der Turm auf d5 war zu haben.")
        #expect(result.better.text.hasSuffix("Damit hättest du deinen Rückstand an Figuren aufgeholt."))
        #expect(!result.better.text.contains("den Turm gewonnen"))
    }

    @Test func mateNamesTheFirstMove() {
        let result = talk("7k/6pp/8/8/8/q7/5PPP/1R4K1 w - - 0 1", "b1b7", best: "h2h3", reply: "a3a1 b7b1 a1b1", .centipawns(-300), .mate(-2))
        #expect(result.problem.text == "Jetzt kann dein Gegner in 2 Zügen matt setzen. Zuerst gibt er mit der Dame auf a1 Schach.")
    }

    /// Dass die Figur bleibt, folgt schon aus der Ursache. Neu ist, wodurch.
    @Test func defenceIsNamed() {
        let result = talk("4k3/8/4p3/8/2n5/8/2PP3P/2R1K2R b - - 0 1", "e6e5", best: "e6e5", reply: "")
        #expect(result.better.text == "Einen besseren Zug gab es hier nicht.")
        let guarded = talk("3qk3/7p/8/8/3P4/8/4P2P/3QK3 w - - 0 1", "h2h3", best: "e2e3", reply: "d8d4 d1d4", .centipawns(100), .centipawns(-100))
        #expect(!guarded.better.text.contains("behalten"))
    }

    /// Ohne Beleg bleibt der Satz allgemein, statt etwas zu erfinden.
    @Test func nothingProvenStaysGeneral() {
        let result = talk("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", "a2a3", best: "b2b3", reply: "a7a6", .centipawns(100), .centipawns(-100))
        #expect(!result.isConcrete)
        #expect(result.objection == nil)
        #expect(result.better.text.contains("Gewinnchance"))
    }
}

@Suite struct StudyEngineTests {
    private let fen = "3rr1k1/5ppp/8/8/8/8/3Q1PPP/3R2K1 w - - 0 1"
    private let key = "3rr1k1/5ppp/8/8/8/8/3Q1PPP/3R2K1"

    @Test func asksForTheCaptureAPersonSees() async {
        // Die beste Antwort ist ein anderer Zug, die Frage gilt trotzdem dem Zurückschlagen.
        let engine = Script([key + " d2d8": ("h7h6 d8e8", .centipawns(-900)), key + " d2d8 e8d8": ("d1d8", .mate(1))])
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(900), pv: ["d2d8", "h7h6", "d8e8"], depth: 14)])
        let study = await Study.of(evaluation, in: position(fen), engine: engine)
        #expect(study?.retaliation?.move.uci == "e8d8")
        #expect(study?.retaliation?.score == .mate(1))
        #expect(await engine.asked.count == 2)
    }

    @Test func searchesDeeperOnlyWhenInDoubt() async {
        let engine = Script([key + " d2a5": ("d8d1", .centipawns(500)), "tief " + key: ("d2d8 h7h6 d8e8", .centipawns(900)), key + " d2d8 e8d8": ("d1d8", .mate(1))])
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(300), pv: ["d2a5"], depth: 14)])
        let study = await Study.of(evaluation, in: position(fen), engine: engine)
        #expect(study?.best.first?.uci == "d2d8")
        #expect(await engine.asked.count { ($0.nodes ?? 0) > 400_000 } == 1)
    }

    @Test func silentEngineLeavesTheOldTexts() async {
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(900), pv: ["d2d8", "h7h6", "d8e8"], depth: 14)])
        let study = await Study.of(evaluation, in: position(fen), engine: Script([:]))
        #expect(study != nil)
        #expect(study?.retaliation == nil)
    }
}
