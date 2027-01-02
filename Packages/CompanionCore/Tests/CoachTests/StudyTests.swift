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
            == "Schlägt dein Gegner den Läufer mit dem König, schlägst du mit deiner Dame die Dame auf d8. Unterm Strich bekommst du die Dame und einen Bauern für einen Läufer.")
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
        #expect(result.better.text.hasSuffix("Dann hätte dir der Turm auf a1 kein Schach geben können."))
    }

    /// Ohne anderen Grund genügt, was der bessere Zug nicht kostet. „Der Vorteil zeigt sich erst einige Züge später“ wäre hier falsch.
    @Test func betterMoveKeepsTheQueen() {
        let result = talk("rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", "d1g4", best: "e4d5 d8d5 b1c3 d5a5", reply: "c8g4 f1b5",
                          .centipawns(50), .centipawns(-800))
        #expect(result.better.text.hasSuffix("hättest du deine Dame behalten."), "\(result.better.text)")
    }

    /// Der Bauer lässt sich gleich zurückschlagen. Dass die Engine etwas anderes noch besser findet, macht den Tausch nicht zum Gewinn.
    @Test func aCaptureThatCanBeRetakenIsNoGain() {
        let result = talk("rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", "d1g4", best: "e4d5 g8f6 d2d4 e7e6 c2c4", reply: "c8g4 f1b5",
                          .centipawns(50), .centipawns(-800))
        #expect(!result.better.text.contains("mehr gehabt"), "\(result.better.text)")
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

/// Fehler, die beim Gegenlesen des Vergleichs auffielen. Die Stellungen sind dafür gebaut.
@Suite struct FalseClaimTests {
    private func facts(_ fen: String, _ move: String, best: String, reply: String, _ before: Score, _ after: Score) -> MoveFacts {
        MoveFacts(before: position(fen), move: line(move)[0], scoreBefore: before, scoreAfter: after, best: line(best), reply: line(reply))!
    }

    private func talk(_ facts: MoveFacts, retry: (String, String)? = nil) -> LocalCoach.MistakeTalk {
        var study = Study(facts)
        study.retry = retry.map { .init(move: line($0.0)[0], line: line($0.1), score: facts.scoreBefore) }
        return LocalCoach.mistake(facts, study: study)
    }

    /// Nach Läufer e3 fängt der Bauer auf d4 den Läufer. Wer stattdessen schlägt, behält ihn nicht, bekommt aber einen Springer dafür.
    private var trapped: MoveFacts {
        facts("r2qkb1r/p1p2pp1/1pn2n1p/3pp1B1/8/3P4/PPPNPPPP/R2QKBNR w KQkq - 0 1", "g5e3", best: "g5f6 d8f6 g1f3 c8d7",
              reply: "d5d4 e3f4 e5f4 g1f3 f8d6", .centipawns(-20), .centipawns(-300))
    }

    @Test func aTradedPieceIsNotKept() {
        #expect(talk(trapped).better.text.hasSuffix("So hättest du für deinen Läufer wenigstens einen Springer bekommen."), "\(talk(trapped).better.text)")
        // Auch in der Auswertung, die nicht nachrechnet.
        let reason = LocalCoach.reason(trapped, Voice(isPlayer: true))
        #expect(reason.contains("hättest du für deinen Läufer wenigstens einen Springer bekommen.") && !reason.contains("behalten") && !reason.contains("abgetauscht"), "\(reason)")
    }

    @Test func aTradedPieceIsNotRescued() {
        let game = position("3rk3/3nbpp1/5n1p/6B1/8/8/6PP/4KR2 w - - 0 1")
        let found = Purpose.all(line("g5f6 e7f6"), score: .centipawns(0), in: game)
        #expect(!found.contains(.rescues(.bishop)) && found.contains(.trade(.knight)))
    }

    /// Ein Bauer lässt sich nicht „wenigstens“ gegen etwas tauschen.
    @Test func aPawnIsNoBargain() {
        let facts = facts("4k3/1p6/2p5/3P4/8/8/7P/4K3 w - - 0 1", "h2h3", best: "d5c6 b7c6", reply: "c6d5", .centipawns(0), .centipawns(-150))
        #expect(Purpose.fate(of: Square("d5")!, facts) == nil)
    }

    private func continuation(_ facts: MoveFacts) -> String? { LocalCoach.script(for: TalkSituation(facts)).answers[.continuation]?.message.text }

    /// Früher: „Seine beste Antwort wäre, mit seinem Läufer den Läufer auf d2 zu schlagen. Dann könntest du kurz rochieren.“
    @Test func theOutlookSaysWhoAndWhy() {
        #expect(continuation(trapped) == "Am besten schlägt dein Gegner dann mit der Dame zurück. Danach könntest du den Springer von g1 nach f3 ziehen. "
            + "Das bringt eine neue Figur ins Spiel.")
    }

    /// Zurückschlagen gewinnt die Figur nicht, es gleicht nur aus.
    @Test func theOutlookCountsBothSides() {
        let facts = facts("4k3/5ppp/8/1b6/8/2N5/1P3PPP/4K3 b - - 0 1", "h7h6", best: "g7g6 c3b5", reply: "c3b5", .centipawns(0), .centipawns(-300))
        #expect(continuation(facts) == nil, "Zwei Züge ergeben noch keinen Ausblick")
        let trade = self.facts("4k3/1p3ppp/2n5/8/1b6/2N5/1P3PPP/4K2R w K - 0 1", "h2h3", best: "e1g1 b4c3 b2c3", reply: "b4c3 b2c3", .centipawns(0), .centipawns(-150))
        #expect(continuation(trade) == "Am besten schlägt dein Gegner dann mit dem Läufer deinen Springer auf c3. "
            + "Danach könntest du mit dem Bauern zurückschlagen. Unterm Strich tauschst du einen Springer gegen einen Läufer.")
    }

    /// Hat der Folgezug keinen greifbaren Grund, steht dort, was er wert ist.
    @Test func aQuietOutlookSaysHowItStands() {
        func quiet(_ before: Score, _ after: Score) -> String? {
            continuation(facts("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", "a2a3", best: "b2b3 a7a6 c2c3", reply: "a7a6", before, after))
        }
        #expect(quiet(.centipawns(0), .centipawns(-150))?.hasSuffix("Damit steht es etwa ausgeglichen.") == true)
        #expect(quiet(.centipawns(-150), .centipawns(-400))?.hasSuffix("Dein Gegner steht dann immer noch besser, aber nicht so klar wie nach deinem Zug.") == true)
    }

    /// Neben einem Matt zählt eine entwickelte Figur nicht.
    @Test func preventingMateIsTheReason() {
        let start = "rnbqkbnr/pppp1ppp/8/4p3/8/5P2/PPPPP1PP/RNBQKBNR w KQkq - 0 2"
        for best in ["b1c3 d7d5", "e2e4 b8c6"] {
            let found = talk(facts(start, "g2g4", best: best, reply: "d8h4", .centipawns(-60), .mate(-1)))
            #expect(found.better.text.contains("hättest du das Matt verhindert."), "\(best)")
        }
    }

    /// Die Dame wird gegen die Dame getauscht, übrig bleibt der Läufer.
    @Test func aTradeIsNoGain() {
        let game = position("6k1/3b1ppp/5n2/q7/8/1N6/5PPP/3Q2K1 w - - 0 1"), best = line("d1d7 f6d7 b3a5")
        #expect(Motif.find(best, score: .centipawns(300), in: game) == .wins(.bishop, on: Square("d7")!, isImmediate: true))
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(300), pv: ["d1d7", "f6d7", "b3a5"], depth: 14)])
        #expect(LocalCoach.hints(for: game, evaluation: evaluation).set.solution.text == "Schlag mit der Dame den Läufer auf d7. Das gewinnt den Läufer.")
    }

    /// Springer gegen Läufer ist ein Tausch, gewonnen sind nur die Bauern.
    @Test func minorPiecesOffsetEachOther() {
        let game = position("4k3/8/2p5/3b4/8/2N5/1P5P/4K3 w - - 0 1")
        #expect(Motif.find(line("c3d5 c6d5"), score: .centipawns(200), in: game) == nil)
        let pawns = position("6k1/6pp/2p5/3b1p2/8/2N5/1P4PP/3R2K1 w - - 0 1")
        #expect(Motif.find(line("c3d5 c6d5 d1d5 g7g6 d5f5"), score: .centipawns(300), in: pawns) == nil)
    }

    /// Die eigene Figur hat vorher schon dieselbe Art geschlagen: Dann ist sie abgetauscht, nicht verloren.
    @Test func aRecaptureIsNoLoss() {
        let facts = facts("3qk3/3p1p2/2n5/8/3N4/8/5P1P/3QK2R w - - 0 1", "d4c6", best: "d4f3", reply: "d7c6 d1d8 e8d8 h1g1 a7a6", .centipawns(100), .centipawns(-100))
        #expect(facts.loss == nil)
    }

    @Test func aPieceJustTakenWasNotMissed() {
        let facts = facts("2r3k1/5ppp/8/3n4/4P3/8/5PPP/3QK1R1 w - - 0 1", "d1d5", best: "e4d5 c8c5", reply: "c8c1 e1e2 c1g1", .centipawns(600), .centipawns(0))
        let text = talk(facts).problem.text
        #expect(text.hasPrefix("Den Springer zu schlagen war richtig, aber nicht mit der Dame."))
        #expect(!talk(facts).better.text.contains("aufgeholt") && !talk(facts).better.text.contains("mehr gehabt"))
        let quiet = self.facts("2r3k1/5ppp/8/3n4/4P3/8/5PPP/3QK1R1 w - - 0 1", "d1d5", best: "e4d5 c8c5", reply: "c8c7 e1e2", .centipawns(600), .centipawns(0))
        #expect(LocalCoach.mistake(quiet).problem.text == "Den Springer zu schlagen war richtig, aber nicht mit der Dame.")
    }

    /// Den Bauern auf b4 gibt es erst, wenn der Gegner ihn dorthin zieht.
    @Test func aLaterCaptureNeedsItsCondition() {
        let facts = facts("4k3/8/8/1p6/8/P7/6PP/4K3 w - - 0 1", "g2g3", best: "h2h3 b5b4 a3b4", reply: "e8e7", .centipawns(200), .centipawns(20))
        #expect(!Purpose.advantages(facts, Voice(isPlayer: true)).contains { if case .next = $0 { true } else { false } })
        let better = talk(facts).better.text
        #expect(!better.contains("Danach hättest du"))
        // Der Bauer hängt schon jetzt, das bleibt ohne Bedingung wahr.
        let hanging = self.facts("4k3/8/8/1p6/P7/8/6PP/4K3 w - - 0 1", "g2g3", best: "h2h3 e8e7 a4b5", reply: "b5a4", .centipawns(400), .centipawns(0))
        #expect(Purpose.advantages(hanging, Voice(isPlayer: true)).contains { if case .next = $0 { true } else { false } })
    }

    /// Früher: „Zieht dein Gegner dann den Springer nach e2, schlägst du …“, obwohl von diesem Zug nie die Rede war.
    @Test func noReasonFromAnUnlikelyReply() {
        let quiet = facts("4k3/pppp4/8/8/4n3/8/PPPB1P2/4K3 b - - 0 1", "e4f6", best: "e4d2", reply: "a2a3", .centipawns(300), .centipawns(50))
        #expect(!talk(quiet, retry: ("a2a3", "d2b3")).better.text.contains("Zieht dein Gegner dann den Bauern nach a3"))
    }

    /// Zwischen „kann er“ und „danach schlägt er“ fehlte der eigene Zug.
    @Test func theOwnMoveInBetweenIsTold() {
        // Turm e1 fesselt die Dame vor dem König. Nimmt sie ihn, schlägt der Springer zurück.
        let facts = facts("4k3/4qppp/8/8/8/5N2/5PPP/3R2K1 b - - 0 1", "h7h6", best: "e8f8", reply: "d1e1 e7e1 f3e1", .centipawns(100), .centipawns(-300))
        let text = talk(facts).problem.text
        #expect(text.contains("Schlägst du mit der Dame den Turm auf e1, schlägt er mit dem Springer deine Dame."), "\(text)")
        #expect(text.hasSuffix("Unterm Strich gibst du deine Dame für einen Turm."), "\(text)")
    }

    /// „Kurz darauf hättest du ihn gewonnen“: wen?
    @Test func pronounsNeedTheirNoun() {
        let turm = Purpose.Kind.tactic(.wins(.rook, on: Square("e4")!, isImmediate: false)), voice = Voice(isPlayer: true)
        #expect(Purpose.missed(turm, voice, variant: 0, after: .attacks(.rook, on: Square("e4")!, by: .pawn)) == "Kurz darauf hättest du ihn gewonnen.")
        #expect(Purpose.missed(turm, voice, variant: 0, after: .develops(.knight)) == "Kurz darauf hättest du den Turm gewonnen.")
    }

    @Test func aSmallerLeadIsNotGone() {
        let facts = facts("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", "a2a3", best: "b2b3", reply: "a7a6", .centipawns(290), .centipawns(80))
        for turn in 0..<3 { #expect(!LocalCoach.problem(facts, Voice(isPlayer: true), turn: turn).text.contains("weg")) }
    }

    /// „So stehst du am besten“ erklärt nichts. Hält der Zug das Schlagen aus, ist das die Aussage.
    @Test func aSoundOfferSaysSo() {
        var study = Study(best: line("e2e4"), bestScore: .centipawns(100))
        study.retaliation = .init(move: line("d5e4")[0], line: line("d1d8"), score: .centipawns(500))
        let game = position("3q2k1/5ppp/8/3p4/8/8/4RPPP/3Q2K1 w - - 0 1")
        let evaluation = PositionEvaluation(lines: [EngineLine(score: .centipawns(100), pv: ["e2e4"], depth: 14)])
        let found = LocalCoach.hints(for: game, evaluation: evaluation, study: study)
        #expect(found.set.solution.text == "Zieh den Turm nach e4. Dort ist er nur scheinbar in Gefahr.")
        #expect(found.objection != nil)
    }
}
