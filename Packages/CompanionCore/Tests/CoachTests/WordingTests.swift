import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import Coach

private func line(_ uci: String) -> [ChessMove] { uci.split(separator: " ").map { ChessMove(uci: String($0))! } }

@Suite struct MovePhraseTests {
    private static let cases: [(fen: String, move: String, toInfinitive: String, participle: String, imperative: String)] = [
        ("rn1qk2r/ppp2ppp/5n2/3Bp3/4P3/3P1P2/PPPN1P1P/R2QK2R w KQkq - 0 9", "d5b7",
         "mit dem Läufer den Bauern auf b7 zu schlagen", "mit dem Läufer den Bauern auf b7 geschlagen", "Schlag mit dem Läufer den Bauern auf b7"),
        (ChessGame.standardFEN, "e2e4", "den Bauern nach e4 zu ziehen", "den Bauern nach e4 gezogen", "Zieh den Bauern nach e4"),
        ("4k3/8/8/8/8/8/8/4K2R w K - 0 1", "e1g1", "kurz zu rochieren", "kurz rochiert", "Rochiere kurz"),
        ("r3k3/8/8/8/8/8/8/4K3 b q - 0 1", "e8c8", "lang zu rochieren", "lang rochiert", "Rochiere lang"),
        ("8/P6k/8/8/8/8/8/K7 w - - 0 1", "a7a8q", "den Bauern nach a8 zu ziehen und eine Dame zu holen",
         "den Bauern nach a8 gezogen und eine Dame geholt", "Zieh den Bauern nach a8 und hol dir eine Dame"),
        ("4k3/8/8/8/8/8/8/R4RK1 w - - 0 1", "a1d1", "den Turm von a1 nach d1 zu ziehen", "den Turm von a1 nach d1 gezogen", "Zieh den Turm von a1 nach d1"),
        ("3qk3/8/8/8/8/8/8/3QK3 w - - 0 1", "d1d8", "mit deiner Dame die Dame auf d8 zu schlagen", "mit deiner Dame die Dame auf d8 geschlagen", "Schlag mit deiner Dame die Dame auf d8"),
    ]

    @Test(arguments: cases.indices) func inflects(index: Int) throws {
        let item = Self.cases[index]
        let phrase = try #require(MovePhrase(line(item.move)[0], in: ChessGame(fen: item.fen)!))
        #expect(phrase.toInfinitive == item.toInfinitive)
        #expect(phrase.participle == item.participle)
        #expect(phrase.imperative == item.imperative)
    }

    /// Über eine Partie wechseln die Muster, derselbe Zug klingt immer gleich.
    @Test func patternsVary() {
        let variants = ChessGame().legalMoves.map { MovePhrase.variant($0, of: MovePhrase.betterVariants) }
        #expect(Set(variants).count == MovePhrase.betterVariants)
        let phrase = MovePhrase(line("e2e4")[0], in: ChessGame())!
        let sentences = (0..<MovePhrase.betterVariants).map { phrase.better(Voice(isPlayer: true), variant: $0) }
        #expect(Set(sentences).count == MovePhrase.betterVariants)
        #expect(sentences.allSatisfy { !CoachText.gluesMoves($0) })
    }
}

/// Zu jedem besseren Zug gehört ein Grund, den der gespielte Zug nicht auch hat.
@Suite struct ReasonTests {
    private func talk(_ fen: String, _ move: String, best: String, reply: String, _ before: Int, _ after: Int) -> String {
        LocalCoach.mistake(MoveFacts(before: ChessGame(fen: fen)!, move: line(move)[0], scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                     best: line(best), reply: line(reply))!).better.text
    }

    /// Im Schach: Beide Züge wehren es ab, nur der Bauer greift dabei den Läufer an.
    @Test func blockWithTempo() {
        let text = talk("rn1qk1nr/ppp2ppp/8/3Bp3/1b2P3/3P1P2/PPP2P1P/RNBQK2R w KQkq - 1 7", "c1d2",
                        best: "c2c3 b4d6 d1b3", reply: "b4d2 b1d2 c7c6", 540, 190)
        #expect(text.contains("den Bauern nach c3"))
        #expect(text.contains("den Läufer auf b4 angegriffen"))
        #expect(!text.contains("Schach"))
    }

    @Test func laterGainNamesTheThreat() {
        let text = talk("rn1qk2r/ppp2ppp/5n2/3Bp3/4P3/3P1P2/PPPN1P1P/R2QK2R w KQkq - 0 9", "d1e2",
                        best: "d5b7 b8d7 b7a8 d8a8 d1e2", reply: "f6d5 e4d5 d8d5", 500, 100)
        #expect(text.contains("mit dem Läufer den Bauern auf b7"))
        #expect(text.contains("den Turm auf a8 angegriffen"))
        #expect(text.contains("Kurz darauf hättest du ihn gewonnen."))
    }

    @Test func keepsThePiece() {
        // Der Springer steht gut, der gespielte Zug stellt ihn ein.
        let text = talk("4k3/8/2p5/8/8/2N5/3PP3/4K3 w - - 0 1", "c3d5", best: "e1f2", reply: "c6d5", 100, -300)
        #expect(text.contains("deinen Springer behalten"))
    }

    @Test func castlingRight() {
        let text = talk("r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4", "e1e2", best: "h2h3 h7h6", reply: "h7h6", 30, -60)
        #expect(text.contains("die Rochade weiter in der Hand gehabt"))
    }

    @Test func nextMove() {
        let text = talk("r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4", "a2a3", best: "h2h3 h7h6 e1g1", reply: "h7h6 b2b4", 30, -60)
        #expect(text.contains("hättest du kurz rochieren können."))
    }

    /// Ohne belegbaren Grund steht dort die Folge statt einer Behauptung.
    @Test func honestFallback() {
        let text = talk("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", "a2a3", best: "b2b3", reply: "a7a6", 200, 0)
        #expect(text.contains("Deine Gewinnchance wäre bei 68 % geblieben, jetzt sind es 50 %."))
    }
}

@Suite struct CoachTextTests {
    @Test func longTextsAreSplit() {
        #expect(CoachText.paragraphs("Eins. Zwei. Drei. Vier. Fünf.") == ["Eins. Zwei.", "Drei. Vier.", "Fünf."])
        #expect(CoachText.paragraphs("Eins. Zwei.") == ["Eins. Zwei."])
        #expect(CoachText.paragraphs("Eins.\n\nZwei.\nDrei.") == ["Eins.", "Zwei.", "Drei."])
        #expect(CoachText.paragraphs("").isEmpty)
    }

    @Test func abbreviationsAndNumbersDoNotEndASentence() {
        #expect(CoachText.paragraphs("Prüf z. B. Schachs. Im 14. Zug war es so weit. Merk dir das!") == ["Prüf z. B. Schachs. Im 14. Zug war es so weit.", "Merk dir das!"])
        #expect(CoachText.paragraphs("„Warum?“ Darum. Gut.") == ["„Warum?“ Darum.", "Gut."])
    }

    @Test func recognizesGluedMoves() {
        #expect(CoachText.gluesMoves("Besser wäre Läufer schlägt den Bauern auf b7 gewesen, denn"))
        #expect(CoachText.gluesMoves("Nach Dame nach e2 konnte der Springer"))
        #expect(!CoachText.gluesMoves("Du hättest mit dem Läufer den Bauern auf b7 schlagen können. Nach deinem Damenzug nach e2 ging das nicht mehr."))
    }
}
