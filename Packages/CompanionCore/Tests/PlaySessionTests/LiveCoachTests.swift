import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Bewertet nach Zugfolge; unbekannte Stellungen gelten als ausgeglichen.
private actor ScriptedAnalyzer: PositionAnalyzer {
    private let script: [String: [EngineLine]]
    private(set) var asked: [String] = []
    private(set) var limits: [SearchLimit] = []
    init(_ script: [String: [EngineLine]]) { self.script = script }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let key = position.moves.joined(separator: " ")
        asked.append(key)
        limits.append(limit)
        guard let lines = script[key] else { return PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: [], depth: 1)]) }
        if lines.isEmpty { throw EngineError.failed("kaputt") }
        return PositionEvaluation(lines: lines)
    }
}

/// Kommt erst mit mehr Zeit über die ersten Züge hinaus.
private actor StarvedAnalyzer: PositionAnalyzer {
    private(set) var times: [Int] = []

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        times.append(limit.moveTimeMilliseconds ?? 0)
        return PositionEvaluation(lines: [times.count == 1 ? EngineLine(score: .centipawns(90), pv: ["d1h5"], depth: 2)
            : EngineLine(score: .centipawns(60), pv: ["b1c3"], depth: 12)])
    }
}

private struct ReplyingOpponent: MoveProvider {
    var reply: String
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { ChessMove(uci: reply)! }
}

private actor FakeCoach: ChessCoach {
    private(set) var calls = 0
    private let delay: Duration
    private let error: CoachError?
    init(delay: Duration = .zero, error: CoachError? = nil) { self.delay = delay; self.error = error }

    private func work() async throws {
        calls += 1
        try await Task.sleep(for: delay)
        if let error { throw error }
    }

    func hints(following question: CoachMessage, for game: ChessGame, evaluation: PositionEvaluation, player: Side, playerElo: Int) async throws -> HintSet {
        try await work()
        return HintSet(question: question, idea: CoachMessage(text: "Idee von Claude"), solution: CoachMessage(text: "Lösung von Claude"))
    }
    func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> CoachMessage {
        try await work()
        return CoachMessage(text: "Erklärung von Claude")
    }
    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport { throw CoachError.refused }
    func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame, player: Side, playerElo: Int) async throws -> CoachMessage {
        throw CoachError.refused
    }
}

private func line(_ score: Score, _ pv: String) -> EngineLine { EngineLine(score: score, pv: pv.split(separator: " ").map(String.init), depth: 10) }


private let opening = ["e2e4", "d7d5"]
private let key = "e2e4 d7d5"
/// 2. Dg4 verliert die Dame an den Läufer.
private let queenLoss: [String: [EngineLine]] = [
    key: [line(.centipawns(60), "e4d5 d8d5"), line(.centipawns(20), "b1c3"), line(.centipawns(10), "d2d3")],
    key + " d1g4": [line(.centipawns(900), "c8g4 f2f3")],
]
/// 2. g4 ist schlecht, ohne dass sofort etwas verloren geht.
private let vague: [String: [EngineLine]] = [
    key: [line(.centipawns(60), "e4d5 d8d5"), line(.centipawns(-150), "g2g4 a7a6")],
]

@MainActor private func eventually(_ what: String = "", _ condition: () async -> Bool) async {
    for _ in 0..<400 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Zeit abgelaufen: \(what)")
}

@MainActor private func session(_ analyzer: any PositionAnalyzer, coach: FakeCoach? = nil, isOn: @escaping @MainActor () -> Bool = { true }, patience: Duration = .seconds(60),
                                coachPatience: Duration = .seconds(60), board: BoardHub? = nil) throws -> GameSession {
    let record = GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, moves: opening.map { ChessMove(uci: $0)! })
    let session = try GameSession(record: record, opponent: ReplyingOpponent(reply: "a7a6"), analyzer: analyzer, coach: coach,
                                  isLiveCoachOn: { _, _ in isOn() }, board: board, thinkTime: .none, nudgePatience: patience, coachPatience: coachPatience)
    session.start()
    return session
}

extension GameSession {
    /// Öffnet die Meldung und wartet, bis der Coach nachgerechnet hat.
    fileprivate func openAndRead() async {
        openTalk()
        await eventually("Ursache") { self.talk?.messages.isEmpty == false }
    }
    /// Deckt die nächste Stufe auf, auch wenn sie noch entsteht.
    fileprivate func revealNext() async {
        let count = talk?.messages.count ?? 0
        showNext()
        await eventually("Stufe \(count + 1)") { self.talk?.messages.count == count + 1 }
    }
}

@MainActor @Suite struct LiveCoachTests {
    private let blunder = ChessMove(uci: "d1g4")!

    @Test func blunderHoldsTheOpponent() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss))
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        #expect(session.talk?.isOpen == false)
        #expect(session.talk?.teaser == "Schau noch einmal auf deine Dame.")
        #expect(session.coachBoard == nil)
        try await Task.sleep(for: .milliseconds(60))
        #expect(session.game.moves.count == 3)

        await session.openAndRead()
        #expect(session.talk?.messages.map(\.text) == ["Deine Dame steht dort ungedeckt. Dein Gegner kann sie mit dem Läufer schlagen."])
        #expect(session.talk?.questions.map(\.kind) == [.better])
        #expect(session.coachBoard?.placement == session.game.placement)
        session.ask(.better)
        #expect(session.talk?.messages.count == 2)
        #expect(session.talk?.questions.contains { $0.kind == .better } == false)
        // Der bessere Zug wird in der Stellung davor gezeigt.
        #expect(session.coachBoard?.placement[Square("d1")!] == Piece(.white, .queen))

        session.closeTalk()
        #expect(session.talk == nil)
        await eventually { session.game.uciMoves.last == "a7a6" }
        #expect(session.phase == .playerToMove)
    }

    @Test func ignoredNudgeLetsTheGameGoOnAndVanishesWithTheNextMove() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30))
        session.play(blunder)
        await eventually { session.phase == .playerToMove && session.game.moves.count == 4 }
        #expect(session.talk?.isOpen == false)
        session.play(ChessMove(uci: "b1c3")!)
        #expect(session.talk == nil)
    }

    @Test func switchingOffClosesTheNudgeAndLetsTheOpponentMove() async throws {
        var isOn = true
        let session = try session(ScriptedAnalyzer(queenLoss), isOn: { isOn })
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        session.liveCoachChanged()
        #expect(session.talk != nil)
        isOn = false
        session.liveCoachChanged()
        #expect(session.talk == nil)
        await eventually { session.phase == .playerToMove && session.game.moves.count == 4 }
    }

    /// Die Suche nach dem Zug läuft noch, wenn der Spieler ausschaltet.
    @Test func switchingOffDuringTheSearchKeepsTheCoachQuiet() async throws {
        var isOn = true
        let session = try session(ScriptedAnalyzer(queenLoss), isOn: { isOn })
        session.play(blunder)
        isOn = false
        session.liveCoachChanged()
        await eventually { session.phase == .playerToMove && session.game.moves.count == 4 }
        #expect(session.talk == nil)
    }

    @Test func switchingOffKeepsTheHint() async throws {
        var isOn = true
        let session = try session(ScriptedAnalyzer(queenLoss), isOn: { isOn })
        session.requestHint()
        await eventually { session.talk?.kind == .hint }
        isOn = false
        session.liveCoachChanged()
        #expect(session.talk?.kind == .hint)
    }

    /// Der Bildschirm zeigt, wie lange der Gegner noch wartet.
    @Test func showsHowLongTheOpponentWaits() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .seconds(7))
        #expect(session.opponentPause == nil)
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        let pause = try #require(session.opponentPause)
        #expect(pause.lowerBound.duration(to: pause.upperBound) == .seconds(7))
        await session.openAndRead()
        #expect(session.opponentPause == nil, "Aufgeklappt wartet er ohne Frist")
        session.closeTalk()
        #expect(session.opponentPause == nil)
    }

    @Test func pauseEndsWithTheNextMove() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30))
        session.play(blunder)
        await eventually { session.game.moves.count == 4 }
        #expect(session.opponentPause == nil)
    }

    @Test func openNudgeKeepsWaiting() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(80))
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        await session.openAndRead()
        try await Task.sleep(for: .milliseconds(200))
        #expect(session.phase == .coachInterrupts)
    }

    @Test func takingBackIsVoluntaryAndNotRepeated() async throws {
        let analyzer = ScriptedAnalyzer(queenLoss)
        let session = try session(analyzer)
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        session.takeBack()
        #expect(session.game.uciMoves == opening)
        #expect(session.talk == nil)
        // Wer den Zug trotzdem spielt, wird nicht noch einmal belehrt, und nichts wird neu berechnet.
        session.play(blunder)
        await eventually { session.game.moves.count == 4 }
        #expect(session.talk == nil)
        #expect(await analyzer.asked.count { $0 == key } == 1)
        #expect(await analyzer.asked.count { $0 == key + " d1g4" } == 1)
    }

    @Test func goodMoveNeedsNoSecondSearch() async throws {
        let analyzer = ScriptedAnalyzer(queenLoss)
        let session = try session(analyzer)
        session.play(ChessMove(uci: "b1c3")!)
        await eventually { session.game.moves.count == 4 }
        #expect(session.talk == nil)
        #expect(await !analyzer.asked.contains(key + " b1c3"))
    }

    /// Auf langsamen Geräten soll kein guter Zug als schwach gelten, nur weil die Suche flach blieb.
    @Test func searchesAsDeepAsTheReview() async throws {
        let analyzer = ScriptedAnalyzer(queenLoss)
        let session = try session(analyzer)
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        #expect(await analyzer.limits.prefix(2) == [GameReviewer.defaultLimit, GameReviewer.defaultLimit])
    }

    @Test func switchedOffMeansNoAnalysis() async throws {
        let analyzer = ScriptedAnalyzer(queenLoss)
        let session = try session(analyzer, isOn: { false })
        session.play(blunder)
        await eventually { session.game.moves.count == 4 }
        #expect(session.talk == nil)
        #expect(await analyzer.asked.isEmpty)
    }

    @Test func brokenEngineDoesNotStopTheGame() async throws {
        let session = try session(ScriptedAnalyzer([key: []]))
        session.play(blunder)
        await eventually { session.game.moves.count == 4 }
        #expect(session.talk == nil)
    }

    /// Claude wird erst beim Aufklappen gefragt, und nur, wenn die Regeln nichts Konkretes wissen.
    @Test func claudeOnlyForUnclearMistakes() async throws {
        let clear = FakeCoach(), unclear = FakeCoach()
        let first = try session(ScriptedAnalyzer(queenLoss), coach: clear)
        first.play(blunder)
        await eventually { first.phase == .coachInterrupts }
        await first.openAndRead()
        #expect(first.talk?.isWaiting == false)
        #expect(await clear.calls == 0)

        let second = try session(ScriptedAnalyzer(vague), coach: unclear)
        second.play(ChessMove(uci: "g2g4")!)
        await eventually { second.phase == .coachInterrupts }
        #expect(await unclear.calls == 0)
        await second.openAndRead()
        #expect(second.talk?.messages.first?.text != "Erklärung von Claude")
        await eventually { second.talk?.messages.last?.text == "Erklärung von Claude" }
        #expect(second.talk?.isWaiting == false)
        #expect(second.talk?.questions.first?.kind == .better)
        #expect(await unclear.calls == 1)
    }
}

@MainActor @Suite struct HintFlowTests {
    private let unclear = [key: [line(.centipawns(60), "a2a3 a7a6")]]

    @Test func localHintIsCompleteAtOnce() async throws {
        let coach = FakeCoach()
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "b1c3 a7a6")]]), coach: coach)
        session.requestHint()
        #expect(session.talk?.isWaiting == true)
        await eventually { session.talk?.messages.count == 1 }
        #expect(session.talk?.next == .idea)
        await session.revealNext()
        #expect(session.talk?.next == .solution)
        await session.revealNext()
        #expect(session.talk?.messages.count == 3)
        #expect(session.talk?.next == nil)
        #expect(session.coachBoard?.annotation.arrows.count == 1)
        #expect(await coach.calls == 0)
    }

    /// Unter fast gleich guten Zügen zählt der, den ein Einsteiger versteht. Idee und Lösung meinen denselben.
    @Test func hintPrefersAMoveWithAReason() async throws {
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "a2a3 a7a6"), line(.centipawns(50), "b1c3 a7a6")]]), coach: FakeCoach())
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        await session.revealNext()
        await session.revealNext()
        #expect(session.talk?.solution == ChessMove(uci: "b1c3"))
    }

    /// Auf einem ausgelasteten Gerät endete die Suche fast sofort, und der Coach riet nach 1. e4 e5 zur Dame nach h5.
    @Test func aStarvedSearchIsRepeatedWithMoreTime() async throws {
        let analyzer = StarvedAnalyzer()
        let session = try session(analyzer)
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        await session.revealNext()
        await session.revealNext()
        #expect(session.talk?.solution == ChessMove(uci: "b1c3"))
        let times = await analyzer.times
        #expect(times.count > 1 && times[0] < times[1])
    }

    @Test func askingAgainRevealsMore() async throws {
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "b1c3 a7a6")]]))
        session.requestHint()
        #expect(!session.canRequestHint)
        await eventually { session.talk?.messages.count == 1 }
        session.requestHint()
        await eventually { session.talk?.messages.count == 2 }
        session.requestHint()
        #expect(session.talk?.messages.count == 3)
        #expect(!session.canRequestHint)
        session.closeTalk()
        #expect(session.canRequestHint)
    }

    @Test func claudeFillsTheLaterLevelsWithOneRequest() async throws {
        let coach = FakeCoach(delay: .milliseconds(50))
        let session = try session(ScriptedAnalyzer(unclear), coach: coach)
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        // Zu schnell geklickt: Die Nachricht bleibt stehen, die nächste kommt dazu.
        session.showNext()
        #expect(session.talk?.messages.count == 1)
        #expect(session.talk?.isWaiting == true)
        await eventually { session.talk?.messages.last?.text == "Idee von Claude" }
        session.showNext()
        #expect(session.talk?.messages.last?.text == "Lösung von Claude")
        #expect(await coach.calls == 1)
    }

    @Test(arguments: [CoachError.offline, nil]) func slowOrFailingClaudeFallsBack(error: CoachError?) async throws {
        let coach = FakeCoach(delay: error == nil ? .seconds(60) : .zero, error: error)
        let session = try session(ScriptedAnalyzer(unclear), coach: coach, coachPatience: .milliseconds(40))
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        session.showNext()
        await eventually { session.talk?.messages.count == 2 }
        #expect(session.talk?.messages.last?.text != "Idee von Claude")
        session.showNext()
        #expect(session.talk?.messages.count == 3)
    }

    /// Spec C4: Erst die Lösung leuchtet am Brett, die Stufen davor verraten nichts.
    @Test func onlyTheSolutionLightsUp() async throws {
        let game = try ChessGame(moves: opening.map { ChessMove(uci: $0)! })
        let board = SimulatedBoard(placement: game.placement)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "b1c3 a7a6")]]), board: hub)
        await eventually("Brett stimmt") { hub.status == .inSync && !hub.isSettingUp }
        session.requestHint()
        await eventually("Frage") { session.talk?.messages.count == 1 }
        await session.revealNext()
        #expect(!hub.isShowingAdvice)
        await session.revealNext()
        #expect(hub.isShowingAdvice)
        #expect(hub.litSquares == [Square("b1")!, Square("c3")!])
        session.closeTalk()
        #expect(!hub.isShowingAdvice)
        session.pause()
    }

    @Test func coachIsReadAloudAsShown() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss))
        session.play(ChessMove(uci: "d1g4")!)
        await eventually { session.phase == .coachInterrupts }
        #expect(session.narration.coach == ["Schau noch einmal auf deine Dame."])
        await session.openAndRead()
        session.showNext()
        #expect(session.narration.coach == session.talk?.messages.map(\.text))
        session.closeTalk()
        #expect(session.narration.coach.isEmpty)
    }

    /// Einmal je Partie, sonst stünde der Satz unter jedem Tipp.
    @Test func dailyLimitIsExplainedOnce() async throws {
        let session = try session(ScriptedAnalyzer(unclear), coach: FakeCoach(error: .dailyLimit))
        session.requestHint()
        await eventually { session.talk?.outage == .dailyLimit }
        session.showNext()
        #expect(session.talk?.messages.count == 2)
        session.closeTalk()
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        session.showNext()
        await eventually { session.talk?.messages.count == 2 }
        #expect(session.talk?.outage == nil)
    }

    @Test func singleUnusableAnswerStaysUnnoticed() async throws {
        let session = try session(ScriptedAnalyzer(unclear), coach: FakeCoach(error: .unusableAnswer))
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        session.showNext()
        await eventually { session.talk?.messages.count == 2 }
        #expect(session.talk?.outage == nil)
    }

    @Test func movingOnEndsTheHint() async throws {
        let session = try session(ScriptedAnalyzer(unclear))
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        session.play(ChessMove(uci: "a2a3")!)
        #expect(session.talk == nil)
    }

    @Test func failingEngineIsReported() async throws {
        let session = try session(ScriptedAnalyzer([key: []]))
        session.requestHint()
        await eventually { session.hintFailed }
        #expect(session.talk == nil)
    }
}
