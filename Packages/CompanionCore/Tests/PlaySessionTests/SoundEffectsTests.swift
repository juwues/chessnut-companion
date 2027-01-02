import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

@MainActor private final class FakeSounds: SoundOutput {
    private(set) var played: [SoundCue] = []
    func play(_ cue: SoundCue) { played.append(cue) }
}

@MainActor private final class SlowSpeech: SpeechOutput {
    private var done: CheckedContinuation<Void, Never>?
    var isSpeaking: Bool { done != nil }
    func speak(_ text: String) async { await withCheckedContinuation { done = $0 } }
    func stop() {}
    func rest() {}
    func finish() { done?.resume(); done = nil }
}

private struct NoOpponent: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { throw EngineError.failed("niemand da") }
}

/// Spec P21: Klänge.
@MainActor @Suite struct SoundEffectsTests {
    private let output = FakeSounds()
    private let speech = SlowSpeech()
    private let id = UUID()

    private func now(_ ply: Int, _ move: SoundCue? = .move, isWon: Bool = false) -> SoundMoment { SoundMoment(game: id, ply: ply, move: move, isWon: isWon) }

    private func effects(gap: Duration = .zero, isOn: Bool = true) -> SoundEffects {
        SoundEffects(output: output, narrator: Narrator(output: speech), pause: { _ in gap }) { isOn }
    }

    private func moment(_ moves: String, side: Side = .white, isTwoPlayer: Bool = false, outcome: GameOutcome? = nil,
                        isAtBoard: Bool = false, readsMoves: Bool = false) throws -> SoundMoment {
        var record = GameRecord(opponent: isTwoPlayer ? nil : .maia(.small, elo: 1500), playerSide: side,
                                moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! })
        record.outcome = outcome
        let session = try GameSession(record: record, opponent: NoOpponent())
        session.start()
        defer { session.pause() }
        return session.soundMoment(isAtBoard: isAtBoard, reads: readsMoves ? .moves : [])
    }

    // MARK: - Welcher Klang

    @Test func hearsWhatThePieceDoes() throws {
        #expect(try moment("").move == nil)
        #expect(try moment("e2e4").move == .move)
        #expect(try moment("e2e4 d7d5 e4d5").move == .capture)
        #expect(try moment("e2e4 a7a6 e4e5 d7d5 e5d6").move == .capture, "En passant")
        #expect(try moment("e2e4 e7e5 g1f3 g8f6 f1c4 f8c5 e1g1").move == .castle)
        #expect(try moment("e2e4 e7e5 g1f3 g8f6 f1c4 f8c5 e1e2").move == .move, "Ein Königszug ist keine Rochade")
    }

    /// Dort klingt die echte Figur.
    @Test func boardMovesAreSilentButTheWinIsNot() throws {
        #expect(try moment("e2e4", isAtBoard: true).move == nil)
        let won = try moment("e2e4 e7e5", outcome: .win(.white, .resignation), isAtBoard: true)
        #expect(won.move == nil && won.isWon)
    }

    @Test func aNarratedMoveNeedsNoSound() throws {
        #expect(try moment("e2e4 e7e5", readsMoves: true).move == nil)
        #expect(try moment("e2e4 e7e5").move == .move)
        #expect(try moment("e2e4", readsMoves: true).move == .move, "Eigene Züge sagt niemand an")
        #expect(try moment("e2e4 e7e5", isTwoPlayer: true, readsMoves: true).move == .move, "Zu zweit auch nicht")
    }

    @Test func onlyAWinHereIsCelebrated() throws {
        #expect(try !moment("e2e4 e7e5", outcome: .win(.black, .resignation)).isWon)
        #expect(try !moment("e2e4 e7e5", outcome: .draw(.agreement)).isWon)
        #expect(try moment("e2e4 e7e5", isTwoPlayer: true, outcome: .win(.black, .resignation)).isWon)
    }

    // MARK: - Wann

    @Test func onlyNewMovesSound() {
        let effects = effects()
        effects.follow(now(4))
        #expect(output.played.isEmpty, "Fortgesetzt ist nichts gezogen")
        effects.follow(now(5, .capture))
        effects.follow(now(5, .capture))
        effects.follow(now(3))
        #expect(output.played == [.capture], "Zurückgenommen auch nicht")
        effects.follow(now(4))
        #expect(output.played == [.capture, .move])
        effects.follow(SoundMoment(game: UUID(), ply: 9, move: .move, isWon: true))
        #expect(output.played.count == 2, "Eine andere Partie")
    }

    /// Am Brett liegt das iPhone daneben, da soll man die Meldung des Live-Coachs hören. Einmal, auch wenn der Gegner danach zieht.
    @Test func theCoachIsHeardAtTheBoard() {
        let effects = effects()
        func nudge(_ ply: Int, _ nudge: Int?, isAudible: Bool = true) -> SoundMoment {
            SoundMoment(game: id, ply: ply, move: nil, isWon: false, nudge: nudge, isNudgeAudible: isAudible)
        }
        effects.follow(nudge(5, nil))
        effects.follow(nudge(5, 5))
        effects.follow(nudge(6, 5))
        effects.follow(nudge(6, nil))
        #expect(output.played == [.nudge])
        effects.follow(nudge(7, 7, isAudible: false))
        effects.follow(nudge(7, 7))
        #expect(output.played == [.nudge], "Wer das Brett erst danach verbindet, sieht sie schon")
        effects.follow(nudge(4, nil))
        effects.follow(nudge(5, 5))
        #expect(output.played == [.nudge, .nudge], "Nach dem Zurücknehmen ist es eine neue")
    }

    @Test func theWinComesOnceAndAfterThePiece() async {
        let effects = effects(gap: .milliseconds(80))
        effects.follow(now(6))
        effects.follow(now(7, .capture, isWon: true))
        #expect(output.played == [.capture], "Erst die Figur")
        effects.follow(now(7, .capture, isWon: true))
        await eventually("Fanfare") { output.played == [.capture, .win] }
        try? await Task.sleep(for: .milliseconds(120))
        #expect(output.played == [.capture, .win])
    }

    @Test func theNewPieceSoundsAfterThePawn() async {
        let effects = SoundEffects(output: output, narrator: Narrator(output: speech), exchange: .milliseconds(50)) { true }
        effects.follow(now(6))
        effects.follow(SoundMoment(game: id, ply: 7, move: .capture, isWon: false, isExchange: true))
        #expect(output.played == [.capture])
        await eventually("neue Figur") { output.played == [.capture, .move] }
        effects.follow(SoundMoment(game: id, ply: 9, move: .move, isWon: false, isExchange: true))
        effects.follow(now(8))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(output.played == [.capture, .move, .move], "Zurückgenommen kommt keine mehr")
    }

    @Test func theMatedKingIsHeardOnce() {
        let effects = effects()
        func moment(_ isDown: Bool, isWon: Bool = false) -> SoundMoment { SoundMoment(game: id, ply: 7, move: .move, isWon: isWon, isKingDown: isDown) }
        effects.follow(moment(false))
        effects.follow(moment(true))
        effects.follow(moment(false))
        #expect(output.played == [.capture])
    }

    @Test func aFallenPieceNeedsLonger() { #expect(SoundCue.capture.pause > SoundCue.move.pause) }

    @Test func withoutAPieceTheWinSoundsAtOnce() {
        let effects = effects(gap: .seconds(60))
        effects.follow(now(6, nil))
        effects.follow(now(6, nil, isWon: true))
        #expect(output.played == [.win])
    }

    @Test func theWinLetsTheVoiceFinish() async {
        let narrator = Narrator(output: speech)
        let effects = SoundEffects(output: output, narrator: narrator, pause: { _ in .zero }) { true }
        narrator.follow(Narration(game: id, ply: 6, move: "Bauer nach e5", coach: []))
        await eventually("Stimme") { speech.isSpeaking }
        effects.follow(now(6, nil))
        effects.follow(now(6, nil, isWon: true))
        #expect(output.played.isEmpty)
        speech.finish()
        await eventually("Fanfare") { output.played == [.win] }
    }

    /// Im Hintergrund geschehen, wird nach der Rückkehr nichts nachgeholt.
    @Test func nothingIsMadeUpLater() {
        let effects = effects()
        effects.follow(now(6))
        effects.follow(now(8, isWon: true), isAudible: false)
        effects.follow(now(8, isWon: true))
        #expect(output.played.isEmpty)
    }

    @Test func switchedOffIsSilent() {
        let effects = effects(isOn: false)
        effects.follow(now(6))
        effects.follow(now(7, isWon: true))
        effects.play(.solved)
        #expect(output.played.isEmpty)
    }
}
