import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

@Suite struct GameClockTests {
    private let start = ContinuousClock.now
    private func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    @Test func withoutLimitItCountsUp() {
        var clock = GameClock()
        clock.run(.white, now: start)
        #expect(clock.reading(.white, now: at(7)) == .seconds(7))
        clock.run(.black, now: at(10))
        #expect(clock.reading(.white, now: at(25)) == .seconds(10))
        #expect(clock.reading(.black, now: at(25)) == .seconds(15))
        #expect(clock.deadline == nil)
        #expect(!clock.isLow(.black, now: at(9999)))
    }

    @Test func withLimitItCountsDownAndAddsTheIncrement() {
        var clock = GameClock(control: TimeControl(minutes: 5, increment: 3))
        clock.run(.white, now: start)
        clock.finishMove(.white)
        clock.run(.black, now: at(10))
        #expect(clock.reading(.white, now: at(10)) == .seconds(293))
        #expect(clock.reading(.black, now: at(40)) == .seconds(270))
        #expect(clock.deadline == at(310))
    }

    @Test func neverShowsLessThanNothing() {
        var clock = GameClock(control: TimeControl(minutes: 1))
        clock.run(.white, now: start)
        #expect(clock.reading(.white, now: at(61)) == .zero)
        #expect(clock.hasExpired(.white, now: at(60)))
        #expect(!clock.hasExpired(.white, now: at(59)))
        #expect(!clock.hasExpired(.black, now: at(61)))
    }

    @Test func stoppedClockKeepsItsReading() {
        var clock = GameClock()
        clock.run(.white, now: start)
        clock.run(nil, now: at(4))
        #expect(clock.running == nil)
        #expect(clock.reading(.white, now: at(100)) == .seconds(4))
        // Dieselbe Seite noch einmal zu starten verliert nichts.
        clock.run(.white, now: at(100))
        clock.run(.white, now: at(103))
        #expect(clock.reading(.white, now: at(105)) == .seconds(9))
    }

    /// Gespeichert wird nur die verbrauchte Zeit, nach dem Laden steht die Uhr.
    @Test func survivesSaving() throws {
        var clock = GameClock(control: TimeControl(minutes: 10, increment: 5))
        clock.run(.white, now: start)
        let stopped = clock.stopped(now: at(30))
        #expect(clock.running == .white)
        let loaded = try JSONDecoder().decode(GameClock.self, from: JSONEncoder().encode(stopped))
        #expect(loaded.running == nil)
        #expect(loaded.control == TimeControl(minutes: 10, increment: 5))
        #expect(loaded.reading(.white, now: at(500)) == .seconds(570))
    }

    /// Gemessen wird in Nanosekunden, und keine davon darf beim Lesen kippen.
    @Test func savingKeepsEveryNanosecond() throws {
        for used in stride(from: 1, to: 9_000_000_000_000, by: 4_321_987_653) as StrideTo<Int64> {
            let clock = GameClock(white: .nanoseconds(used), black: .nanoseconds(used / 1_000_003))
            #expect(try JSONDecoder().decode(GameClock.self, from: JSONEncoder().encode(clock)) == clock)
        }
    }

    @Test func lowTimeDependsOnTheLimit() {
        var clock = GameClock(control: TimeControl(minutes: 5))
        clock.run(.white, now: start)
        #expect(!clock.isLow(.white, now: at(269)))
        #expect(clock.isLow(.white, now: at(271)))
    }

    @Test func text() {
        let down = GameClock(control: TimeControl(minutes: 5)), up = GameClock()
        // Herunter wird aufgerundet, damit 0:00 erst bei Ablauf dasteht.
        #expect(down.text(for: .seconds(300)) == "5:00")
        #expect(down.text(for: .milliseconds(59_200)) == "1:00")
        #expect(down.text(for: .milliseconds(9_840)) == "9,8")
        #expect(down.text(for: .milliseconds(10_000)) == "0:10")
        #expect(down.text(for: .zero) == "0:00")
        #expect(down.text(for: .milliseconds(40)) == "0:01")
        #expect(up.text(for: .milliseconds(9_840)) == "0:09")
        #expect(up.text(for: .seconds(3_725)) == "1:02:05")
    }

    @Test func spokenText() {
        #expect(GameClock.spoken(.seconds(61)) == "1 Minute, 1 Sekunde")
        #expect(GameClock.spoken(.seconds(3_720)) == "1 Stunde, 2 Minuten")
        #expect(GameClock.spoken(.zero) == "0 Sekunden")
    }
}

private struct Replies: MoveProvider {
    var move: String?
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        guard let move, let parsed = ChessMove(uci: move) else {
            try await Task.sleep(for: .seconds(60))
            throw EngineError.notAvailable("Maia")
        }
        return parsed
    }
}

@MainActor @Suite struct SessionClockTests {
    private func session(reply: String? = "e7e5", control: TimeControl? = nil, moves: [String] = [], fen: String = ChessGame.standardFEN,
                         used: GameClock? = nil, onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws -> GameSession {
        var record = GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, startFEN: fen,
                                moves: moves.compactMap(ChessMove.init(uci:)), timeControl: control)
        if let used { record.clock = used }
        return try GameSession(record: record, opponent: Replies(move: reply), thinkTime: .none, onChange: { onChange($0.record) })
    }

    private func play(_ uci: String, in session: GameSession) throws {
        #expect(session.play(try #require(ChessMove(uci: uci))))
    }

    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    /// Fast abgelaufene Uhr für Weiß.
    private func almostExpired(_ side: Side = .white) -> GameClock {
        GameClock(control: TimeControl(minutes: 1), white: side == .white ? .milliseconds(59_800) : .zero,
                  black: side == .black ? .milliseconds(59_800) : .zero)
    }

    @Test func startsWithTheFirstMoveAndFollowsTheTurn() async throws {
        let session = try session()
        session.start()
        #expect(session.clock.running == nil)
        try play("e2e4", in: session)
        #expect(session.clock.running == .black)
        await eventually("Antwort") { session.phase == .playerToMove }
        #expect(session.clock.running == .white)
        session.resign()
        #expect(session.clock.running == nil)
    }

    /// Zu zweit wechselt die Phase nicht, die Uhr folgt trotzdem dem Zugrecht. Eine Übergabe behält die Zeiten.
    @Test func followsTwoPlayersAndSurvivesAHandover() async throws {
        let record = GameRecord(opponent: nil, playerSide: .white, timeControl: TimeControl(minutes: 5, increment: 30))
        let session = try GameSession(record: record, opponent: Replies(move: "b8c6"), thinkTime: .none)
        session.start()
        try play("e2e4", in: session)
        #expect(session.phase == .playerToMove)
        #expect(session.clock.running == .black)
        try play("e7e5", in: session)
        #expect(session.clock.running == .white)
        // Die Grenzen sind genau das, was ohne den Zuschlag dieses Zuges höchstens übrig wäre.
        // Engere Werte messen nur, wie schnell der Rechner ist.
        #expect(session.clock.reading(.black, now: .now) > .seconds(300))
        try play("g1f3", in: session)
        session.letComputerTakeOver(.black, as: .maia(.small, elo: 1500))
        await eventually("Antwort") { session.game.moves.count == 4 }
        #expect(session.clock.running == .white)
        #expect(session.clock.reading(.black, now: .now) > .seconds(330))
        session.letHumanTakeOver()
        #expect(session.clock.running == .white)
    }

    @Test func holdingStopsItAndTheNextMoveContinues() async throws {
        let session = try session(moves: ["e2e4", "e7e5"])
        session.start()
        #expect(session.clock.running == .white)
        session.holdClock()
        #expect(session.isClockHeld)
        #expect(session.clock.running == nil)
        session.releaseClock()
        #expect(session.clock.running == .white)
        session.holdClock()
        try play("g1f3", in: session)
        #expect(!session.isClockHeld)
        #expect(session.clock.running == .black)
    }

    /// Wer in eine andere App wechselt, verliert keine Zeit. Eine von Hand angehaltene Uhr bleibt danach stehen.
    @Test func backgroundStopsTheClock() throws {
        let session = try session(moves: ["e2e4", "e7e5"])
        session.start()
        session.setInBackground(true)
        #expect(session.clock.running == nil)
        #expect(!session.isClockHeld)
        session.setInBackground(false)
        #expect(session.clock.running == .white)
        session.holdClock()
        session.setInBackground(true)
        session.setInBackground(false)
        #expect(session.clock.running == nil)
    }

    @Test func runningOutOfTimeLoses() async throws {
        var saved: GameRecord?
        let session = try session(moves: ["e2e4", "e7e5"], used: almostExpired()) { saved = $0 }
        session.start()
        await eventually("Zeit abgelaufen") { session.phase == .over(.win(.black, .timeout)) }
        #expect(saved?.outcome == .win(.black, .timeout))
        #expect(saved?.clock?.reading(.white, now: .now) == .zero)
        #expect(!session.play(try #require(ChessMove(uci: "g1f3"))))
        // Das Ergebnis übersteht das Laden.
        #expect(try saved?.game().outcome == .win(.black, .timeout))
    }

    @Test func computerCanRunOutOfTimeToo() async throws {
        let session = try session(reply: nil, moves: ["e2e4"], used: almostExpired(.black))
        session.start()
        await eventually("Zeit abgelaufen") { session.phase == .over(.win(.white, .timeout)) }
    }

    /// Mit dem König allein kann niemand gewinnen.
    @Test func timeoutAgainstALoneKingIsADraw() async throws {
        let session = try session(moves: ["d1d2", "e8e7"], fen: "4k3/8/8/8/8/8/8/3QK3 w - - 0 1", used: almostExpired())
        session.start()
        await eventually("Remis") { session.phase == .over(.draw(.timeout)) }
    }

    @Test func leavingSavesTheTimeUsed() throws {
        var saved: GameRecord?
        let session = try session(control: TimeControl(minutes: 5), moves: ["e2e4", "e7e5"]) { saved = $0 }
        session.start()
        session.pause()
        #expect(session.clock.running == nil)
        #expect(saved?.clock?.running == nil)
        #expect(saved?.clock?.control == TimeControl(minutes: 5))
    }

    /// Eine leere Partie wird beim Verlassen nicht gespeichert.
    @Test func leavingAnEmptyGameSavesNothing() throws {
        var saves = 0
        let session = try session { _ in saves += 1 }
        session.start()
        session.pause()
        #expect(saves == 0)
    }

    @Test func recordsFromOlderVersionsGetAClock() throws {
        var record = GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white)
        record.clock = nil
        let old = try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(record))
        #expect(old.clock == nil)
        let session = try GameSession(record: old, opponent: Replies())
        #expect(session.clock == GameClock())
    }

    @Test func pgnNamesTheTimeControl() throws {
        let record = GameRecord(opponent: .stockfish(elo: 1600), playerSide: .white, outcome: .win(.black, .timeout),
                                timeControl: TimeControl(minutes: 10, increment: 5))
        let pgn = try record.pgn(playerName: "Test")
        #expect(pgn.contains("[TimeControl \"600+5\"]"))
        #expect(pgn.contains("[Termination \"time forfeit\"]"))
        #expect(pgn.contains("[Result \"0-1\"]"))
    }

    /// Bei knapper Zeit lässt sich der Gegner nicht künstlich Zeit.
    @Test func thinkTimeRespectsTheClock() {
        let time = ThinkTime(pace: .relaxed)
        #expect(time.duration(for: ChessGame(), remaining: .seconds(10)) <= .milliseconds(500))
        #expect(time.duration(for: ChessGame(), remaining: nil) >= .seconds(2))
    }
}
