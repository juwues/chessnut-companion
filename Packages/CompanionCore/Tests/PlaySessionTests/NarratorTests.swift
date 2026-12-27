import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Spricht einen Satz so lange, bis der Test ihn beendet.
@MainActor private final class FakeSpeech: SpeechOutput {
    private(set) var spoken: [String] = []
    private(set) var stops = 0
    private(set) var rests = 0
    private var done: CheckedContinuation<Void, Never>?
    var isSpeaking: Bool { done != nil }

    func speak(_ text: String) async {
        spoken.append(text)
        await withCheckedContinuation { done = $0 }
    }
    func stop() { stops += 1; finish() }
    func rest() { rests += 1 }
    func finish() { done?.resume(); done = nil }
}

/// Spec P13: Vorlesen.
@MainActor @Suite struct NarratorTests {
    private let speech = FakeSpeech()
    private let id = UUID()

    private func now(_ ply: Int, _ move: String? = nil, coach: [String] = []) -> Narration { Narration(game: id, ply: ply, move: move, coach: coach) }

    @Test func readsEachMoveOnce() async {
        let narrator = Narrator(output: speech)
        narrator.follow(now(1))
        narrator.follow(now(2, "Bauer nach e5"))
        await eventually("Zug") { speech.spoken == ["Bauer nach e5"] && speech.isSpeaking }
        narrator.follow(now(2, "Bauer nach e5"))
        speech.finish()
        await eventually("fertig") { speech.rests == 1 }
        // Zurückgenommen: Der Zug davor war schon zu hören.
        narrator.follow(now(0))
        narrator.follow(now(1))
        #expect(speech.spoken == ["Bauer nach e5"])
    }

    @Test func coachAddsAndIsCutWhenHeIsDone() async {
        let narrator = Narrator(output: speech)
        narrator.follow(now(3))
        narrator.follow(now(3, coach: ["Frage"]))
        narrator.follow(now(3, coach: ["Frage", "Idee"]))
        await eventually("Frage") { speech.isSpeaking }
        speech.finish()
        await eventually("Idee") { speech.spoken == ["Frage", "Idee"] && speech.isSpeaking }
        narrator.follow(now(3))
        await eventually("still") { speech.rests == 1 }
        #expect(speech.stops == 1)
    }

    /// Aus der Kurzfassung wird die ganze Erklärung, die Kurzfassung ist überholt.
    @Test func openedMessageReplacesTheTeaser() async {
        let narrator = Narrator(output: speech)
        narrator.follow(now(3))
        narrator.follow(now(3, coach: ["Achte auf deine Dame."]))
        await eventually("Kurzfassung") { speech.isSpeaking }
        narrator.follow(now(3, coach: ["Sie steht ungedeckt."]))
        await eventually("Erklärung") { speech.spoken.last == "Sie steht ungedeckt." }
        #expect(speech.stops == 1)
    }

    @Test func closingTheCoachKeepsTheMove() async {
        let narrator = Narrator(output: speech)
        narrator.follow(now(3, coach: []))
        narrator.follow(now(3, coach: ["Achtung."]))
        await eventually("Coach") { speech.isSpeaking }
        narrator.follow(now(4, "Läufer nach g4", coach: ["Achtung."]))
        narrator.follow(now(4, "Läufer nach g4"))
        await eventually("Zug") { speech.spoken == ["Achtung.", "Läufer nach g4"] && speech.isSpeaking }
        narrator.follow(now(4, "Läufer nach g4", coach: ["Tipp."]))
        narrator.follow(now(4, "Läufer nach g4"))
        #expect(speech.stops == 1, "Den Zug bricht das Ende des Coachs nicht ab")
    }

    /// Eingeschaltet hört man gleich, wo die Partie steht. Ausgeschaltet ist sofort Ruhe.
    @Test func switchingOnAndOff() async {
        let narrator = Narrator(output: speech)
        narrator.follow(now(2, "Bauer nach e5"))
        await eventually("Zug") { speech.isSpeaking }
        narrator.follow(nil)
        await eventually("still") { speech.rests == 1 && !speech.isSpeaking }
        narrator.follow(Narration(game: UUID(), ply: 0, move: nil, coach: []))
        #expect(speech.spoken.count == 1)
    }
}

private struct NoOpponent: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { throw EngineError.failed("niemand da") }
}

@MainActor @Suite struct NarrationTests {
    private func session(_ moves: String, side: Side = .white, isTwoPlayer: Bool = false) throws -> GameSession {
        let record = GameRecord(opponent: isTwoPlayer ? nil : .maia(.small, elo: 1500), playerSide: side,
                                moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! })
        return try GameSession(record: record, opponent: NoOpponent())
    }

    @Test func namesOnlyMovesTheUserHasToMake() throws {
        #expect(try session("e2e4 e7e5").narration.move == "Bauer von e7 nach e5")
        #expect(try session("e2e4 e7e5 g1f3").narration.move == nil)
        #expect(try session("e2e4 e7e5", isTwoPlayer: true).narration.move == nil)
        #expect(try session("e2e4 d7d5 e4d5", side: .black).narration.move == "Bauer von e4 schlägt den Bauern auf d5")
        #expect(try session("e2e4 f7f6 d1h5", side: .black).narration.move == "Dame von d1 nach h5, Schach")
        #expect(try session("f2f3 e7e5 g2g4 d8h4").narration.move == "Dame von d8 nach h4, Schachmatt")
    }
}
