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

private actor FakeWriter: ConversationWriter {
    private(set) var calls = 0
    private let gate: Gate?
    private let error: CoachError?
    init(gate: Gate? = nil, error: CoachError? = nil) { self.gate = gate; self.error = error }

    private func work() async throws {
        calls += 1
        try await gate?.pass()
        if let error { throw error }
    }

    func script(for situation: TalkSituation, from local: ConversationScript, playerElo: Int) async throws -> ConversationScript {
        try await work()
        var script = local
        if !situation.talk.isConcrete { script.explanation = CoachMessage(text: "Ursache von Claude.") }
        script.answers[.better]?.message.text = "Besser von Claude."
        return script
    }

    func hints(for game: ChessGame, evaluation: PositionEvaluation, study: Study?, from local: HintScript, playerElo: Int) async throws -> HintScript {
        try await work()
        var script = local
        script.set.idea.text = "Idee von Claude."
        script.set.solution.text = "Lösung von Claude."
        return script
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

@MainActor private func session(_ analyzer: any PositionAnalyzer, writer: FakeWriter? = nil, isOn: @escaping @MainActor () -> Bool = { true }, patience: Duration = .seconds(60),
                                coachPatience: Duration = .seconds(60), missedPatience: Duration = .seconds(60), board: BoardHub? = nil,
                                control: TimeControl? = nil, onNudge: @escaping @MainActor (NudgeHabit.Reaction) -> Bool = { _ in false }) throws -> GameSession {
    let record = GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, moves: opening.map { ChessMove(uci: $0)! }, timeControl: control)
    let session = try GameSession(record: record, opponent: ReplyingOpponent(reply: "a7a6"), analyzer: analyzer, writer: writer,
                                  isLiveCoachOn: { _, _ in isOn() }, onNudge: onNudge, board: board, thinkTime: .none, nudgePatience: patience, missedPatience: missedPatience, coachPatience: coachPatience)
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

    // MARK: - Stört der Live-Coach?

    /// Die Frage hält die Partie nicht auf, kostet aber auch keine Bedenkzeit.
    @Test func closingUnreadMayLeadToTheQuestionWhetherItDisturbs() async throws {
        var reactions: [NudgeHabit.Reaction] = []
        let session = try session(ScriptedAnalyzer(queenLoss), control: TimeControl(minutes: 5), onNudge: { reactions.append($0); return true })
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        session.dismissTalk()
        #expect(reactions == [.closed] && session.talk == nil && session.offersSilence)
        await eventually { session.phase == .playerToMove && session.game.moves.count == 4 }
        #expect(session.offersSilence && session.clock.running == nil && !session.showsClock(isAtBoard: true))
        session.declineSilence()
        #expect(!session.offersSilence && session.clock.running == .white && session.showsClock(isAtBoard: true))
    }

    @Test func playingOnOrSwitchingOffEndsTheQuestion() async throws {
        for end in [{ $0.play(ChessMove(uci: "b1c3")!) }, { $0.takeBack() }, { $0.requestHint() }, { $0.liveCoachChanged() }, { $0.resign() }] as [@MainActor (GameSession) -> Void] {
            let session = try session(ScriptedAnalyzer(queenLoss), control: TimeControl(minutes: 5), onNudge: { _ in true })
            session.play(blunder)
            await eventually { session.phase == .coachInterrupts }
            session.dismissTalk()
            await eventually { session.phase == .playerToMove && session.game.moves.count == 4 }
            end(session)
            #expect(!session.offersSilence && (session.isEnded || session.clock.running != nil))
        }
    }

    /// Gelesen und dann geschlossen ist der normale Weg, und was von selbst geht, hat niemand abgelehnt.
    @Test func onlyClosingUnreadCounts() async throws {
        var reactions: [NudgeHabit.Reaction] = []
        let reading = try session(ScriptedAnalyzer(queenLoss), onNudge: { reactions.append($0); return $0 == .closed })
        reading.play(blunder)
        await eventually { reading.phase == .coachInterrupts }
        await reading.openAndRead()
        reading.dismissTalk()
        #expect(reactions == [.read] && !reading.offersSilence)

        reactions = []
        let ignoring = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), missedPatience: .milliseconds(60), onNudge: { reactions.append($0); return true })
        ignoring.play(blunder)
        await eventually { ignoring.isTalkMissed }
        await eventually("geht von selbst") { ignoring.talk == nil }
        #expect(reactions.isEmpty && !ignoring.offersSilence)
    }

    /// Auch den verpassten Hinweis kann man wegklicken.
    @Test func closingAMissedNudgeCountsToo() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), onNudge: { $0 == .closed })
        session.play(blunder)
        await eventually { session.isTalkMissed }
        session.dismissTalk()
        #expect(session.offersSilence && session.talk == nil)
    }

    /// Der Gegner hat schon gezogen: Das Brett geht für den Hinweis einen Zug zurück, die Partie nicht.
    @Test func aMissedNudgeShowsThePositionBeforeTheReply() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), control: TimeControl(minutes: 5))
        session.play(blunder)
        let own = session.game.placement
        await eventually { session.game.moves.count == 4 && session.missedTalkTime != nil }
        #expect(session.isTalkMissed && session.coachBoard == nil && session.clock.running == .white)
        await session.openAndRead()
        #expect(!session.isTalkMissed && session.missedTalkTime == nil)
        #expect(session.coachBoard?.placement == own && session.game.moves.count == 4)
        #expect(session.statusText == "Vor dem Gegnerzug" && session.statusDetail == "Dein Zug war: Dame nach g4")
        #expect(session.clock.running == nil, "Beim Lesen steht die Uhr wie sonst auch")
        session.closeTalk()
        #expect(session.talk == nil && session.coachBoard == nil && session.statusText == "Dein Zug" && session.clock.running == .white)
    }

    @Test func aMissedNudgeCanStillBeTakenBack() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30))
        session.play(blunder)
        await eventually { session.isTalkMissed }
        await session.openAndRead()
        session.takeBack()
        #expect(session.game.uciMoves == opening && session.talk == nil && session.phase == .playerToMove)
        // Das Gespräch geht weiter wie nach einer rechtzeitig geöffneten Meldung.
        session.play(ChessMove(uci: "e4d5")!)
        await eventually("Reaktion") { session.remark != nil }
    }

    @Test func playingOnEndsTheMissedNudge() async throws {
        for opens in [true, false] {
            let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30))
            session.play(blunder)
            await eventually { session.isTalkMissed }
            if opens { await session.openAndRead() }
            session.play(ChessMove(uci: "b1c3")!)
            #expect(session.talk == nil && session.coachBoard == nil && session.missedTalkTime == nil)
        }
    }

    /// Wer nur überlegt, den stört sie nicht länger. Geöffnet bleibt sie stehen.
    @Test func aMissedNudgeGoesByItself() async throws {
        let thinking = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), missedPatience: .milliseconds(80))
        thinking.play(blunder)
        await eventually { thinking.isTalkMissed }
        await eventually("geht von selbst") { thinking.talk == nil }
        #expect(thinking.phase == .playerToMove && thinking.missedTalkTime == nil)

        let reading = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), missedPatience: .milliseconds(300))
        reading.play(blunder)
        await eventually { reading.isTalkMissed }
        await reading.openAndRead()
        try await Task.sleep(for: .milliseconds(400))
        #expect(reading.talk?.looksBack == true)
    }

    /// Bei gesperrtem iPhone läuft die Zeit nicht ab, sonst wäre die Meldung weg, bevor man hinschaut.
    @Test func theMissedNudgeWaitsForTheReturn() async throws {
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), missedPatience: .milliseconds(60))
        session.play(blunder)
        session.setInBackground(true)
        await eventually { session.isTalkMissed }
        try await Task.sleep(for: .milliseconds(150))
        #expect(session.isTalkMissed && session.missedTalkTime == nil)
        session.setInBackground(false)
        await eventually { session.talk == nil }
    }

    /// Am Brett zieht man erst den Gegner nach. Danach darf man es für den Hinweis auch zurückstellen.
    @Test func atTheBoardTheTimeStartsAfterTheReplyIsPlayed() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        board.set(try ChessGame(moves: opening.map { ChessMove(uci: $0)! }).placement)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        let session = try session(ScriptedAnalyzer(queenLoss), patience: .milliseconds(30), missedPatience: .seconds(60), board: hub)
        await eventually("bereit") { session.phase == .playerToMove && !hub.isSettingUp }
        func move(_ uci: String) { ChessMove(uci: uci).map { board.move(from: $0.from, to: $0.to) } }
        move("d1g4")
        await eventually("Gegnerzug leuchtet") { session.isTalkMissed && hub.litSquares.count == 2 }
        try await Task.sleep(for: .milliseconds(60))
        #expect(session.missedTalkTime == nil)
        move("a7a6")
        await eventually("nachgezogen") { session.missedTalkTime != nil }
        await session.openAndRead()
        move("a6a7")
        try await Task.sleep(for: .milliseconds(600))
        #expect(session.game.moves.count == 4 && session.boardTask == nil && hub.litSquares.isEmpty)
        move("g4d1")
        await eventually("zurückgenommen") { session.game.uciMoves == opening }
        #expect(session.talk == nil && hub.litSquares.isEmpty)
        session.pause()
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

    /// Viele Meldungen bleiben ungelesen. Die Ursache steht immer sofort da, geschrieben wird für die Fragen danach.
    @Test func claudeIsAskedOnceWhenTheNudgeOpens() async throws {
        let writer = FakeWriter()
        let session = try session(ScriptedAnalyzer(queenLoss), writer: writer)
        session.play(blunder)
        await eventually { session.phase == .coachInterrupts }
        #expect(await writer.calls == 0)
        await session.openAndRead()
        #expect(session.talk?.messages.first?.text.hasPrefix("Deine Dame steht dort ungedeckt.") == true)
        #expect(session.talk?.isWaiting == false)
        session.ask(.better)
        await eventually { session.talk?.messages.last?.text == "Besser von Claude." }
        #expect(await writer.calls == 1)
    }

    @Test func aGeneralCauseIsExplainedAfterwards() async throws {
        let gate = Gate(), writer = FakeWriter(gate: gate)
        let session = try session(ScriptedAnalyzer(vague), writer: writer)
        session.play(ChessMove(uci: "g2g4")!)
        await eventually { session.phase == .coachInterrupts }
        await session.openAndRead()
        #expect(session.talk?.messages.count == 1 && session.talk?.isWaiting == true)
        await gate.open()
        await eventually { session.talk?.messages.last?.text == "Ursache von Claude." }
        #expect(session.talk?.messages.count == 2 && session.talk?.isWaiting == false)
        #expect(session.talk?.questions.first?.kind == .better)
        #expect(await writer.calls == 1)
    }

    /// Wer schon weitergefragt hat, bekommt die genauere Ursache nicht mehr dazwischengeschoben.
    @Test func whoAsksOnSkipsTheExplanation() async throws {
        let gate = Gate(), session = try session(ScriptedAnalyzer(vague), writer: FakeWriter(gate: gate))
        session.play(ChessMove(uci: "g2g4")!)
        await eventually { session.phase == .coachInterrupts }
        await session.openAndRead()
        session.ask(.better)
        #expect(session.talk?.isWaiting == true)
        await gate.open()
        await eventually { session.talk?.messages.count == 2 }
        #expect(session.talk?.messages.last?.text == "Besser von Claude.")
        #expect(session.talk?.turns.last?.question?.kind == .better)
    }
}

@MainActor @Suite struct HintFlowTests {
    private let unclear = [key: [line(.centipawns(60), "a2a3 a7a6")]]

    @Test func localHintIsCompleteAtOnce() async throws {
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "b1c3 a7a6")]]))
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
    }

    /// Unter fast gleich guten Zügen zählt der, den ein Einsteiger versteht. Idee und Lösung meinen denselben.
    @Test func hintPrefersAMoveWithAReason() async throws {
        let session = try session(ScriptedAnalyzer([key: [line(.centipawns(60), "a2a3 a7a6"), line(.centipawns(50), "b1c3 a7a6")]]), writer: FakeWriter())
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
        let gate = Gate(), writer = FakeWriter(gate: gate)
        let session = try session(ScriptedAnalyzer(unclear), writer: writer)
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        // Zu schnell geklickt: Die Nachricht bleibt stehen, die nächste kommt dazu.
        session.showNext()
        #expect(session.talk?.messages.count == 1)
        #expect(session.talk?.isWaiting == true)
        await gate.open()
        await eventually { session.talk?.messages.last?.text == "Idee von Claude." }
        session.showNext()
        #expect(session.talk?.messages.last?.text == "Lösung von Claude.")
        #expect(await writer.calls == 1)
    }

    /// Die Idee kam zu früh für Claude, für die Lösung ist die Antwort da.
    @Test func aLateAnswerCountsForTheNextLevel() async throws {
        let gate = Gate()
        let session = try session(ScriptedAnalyzer(unclear), writer: FakeWriter(gate: gate), coachPatience: .milliseconds(200))
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        await session.revealNext()
        let idea = try #require(session.talk?.messages.last?.text)
        #expect(idea != "Idee von Claude.")
        await gate.open()
        await eventually { session.talk?.upcoming.first?.text == "Lösung von Claude." }
        session.showNext()
        #expect(session.talk?.messages.suffix(2).map(\.text) == [idea, "Lösung von Claude."])
    }

    @Test(arguments: [CoachError.offline, nil]) func slowOrFailingClaudeFallsBack(error: CoachError?) async throws {
        let writer = FakeWriter(gate: error == nil ? Gate() : nil, error: error)
        let session = try session(ScriptedAnalyzer(unclear), writer: writer, coachPatience: .milliseconds(40))
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        session.showNext()
        await eventually { session.talk?.messages.count == 2 }
        #expect(session.talk?.messages.last?.text != "Idee von Claude.")
        await session.revealNext()
        #expect(session.talk?.messages.count == 3)
    }

    /// Spec P23: Am Brett steht der Grund da und wird angesagt, beim Zurückstellen ist er wieder weg.
    @Test func forbiddenMoveOnTheBoardIsExplained() async throws {
        let game = try ChessGame(moves: opening.map { ChessMove(uci: $0)! })
        let board = SimulatedBoard(placement: game.placement)
        let hub = BoardHub(connection: board)
        hub.options.playsTones = true
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let session = try session(ScriptedAnalyzer(unclear), board: hub)
        // Vorher ist ein falsches Feld nur eine Abweichung, kein Zugversuch.
        await eventually("Brett gilt") { hub.synchronizer.hasMatched }
        board.move(from: Square("a1")!, to: Square("a5")!)
        await eventually("Grund") { session.boardTask?.title == "Der Weg ist versperrt" }
        #expect(session.narration.refusal == "Der Weg ist versperrt. Auf a2 steht ein Bauer. Stell den Turm zurück auf a1.")
        #expect(session.liveGame.piece == Piece(.white, .rook))
        await eventually("Ton") { board.tones == [.attention] }
        board.move(from: Square("a5")!, to: Square("a1")!)
        await eventually("wieder richtig") { session.boardTask == nil }
        #expect(session.narration.refusal == nil && session.game.moves.count == opening.count)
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
        let session = try session(ScriptedAnalyzer(unclear), writer: FakeWriter(error: .dailyLimit))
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
        let session = try session(ScriptedAnalyzer(unclear), writer: FakeWriter(error: .unusableAnswer))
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
