import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Testing
@testable import PlaySession

@Suite struct ReviewTourTests {
    @Test func highlightsFromStartToEnd() {
        var tour = ReviewTour(moveCount: 10, highlights: [7, 3], selection: [7, 3])
        #expect(tour.ply == 0 && tour.previous == nil && tour.highlightNumber == nil)
        tour.advance()
        #expect(tour.stop == .move(3) && tour.ply == 4 && tour.highlightNumber == 1)
        tour.advance()
        #expect(tour.stop == .move(7) && tour.highlightNumber == 2)
        tour.advance()
        #expect(tour.stop == .end && tour.ply == 10 && tour.next == nil)
        tour.advance()
        #expect(tour.stop == .end)
        tour.goBack()
        #expect(tour.stop == .move(7))
    }

    @Test func selectingKeepsThePosition() {
        var tour = ReviewTour(moveCount: 10, highlights: [3, 7])
        tour.show(ply: 4)
        #expect(tour.next == .move(4) && tour.previous == .move(2))
        tour.selection = [8, 1, 12]
        #expect(tour.stop == .move(3) && tour.next == .move(8) && tour.previous == .move(1))
        tour.goBack()
        // Vor dem ersten ausgewählten Zug gibt es nichts.
        #expect(tour.previous == nil)
        tour.selection = nil
        #expect(tour.previous == .move(0))
    }

    @Test func selectionCanBeginAtTheStart() {
        var tour = ReviewTour(moveCount: 10, highlights: [3, 7], selection: [1, 3])
        tour.includesStart = true
        tour.advance()
        #expect(tour.stop == .move(1) && tour.previous == .start)
        tour.goBack()
        #expect(tour.stop == .start && tour.previous == nil)
        // Zwischen zwei Halten, etwa nach einem Tipp in die Zugliste, geht es zum nächsten in jeder Richtung.
        tour.show(ply: 3)
        #expect(tour.previous == .move(1) && tour.next == .move(3))
        tour.restartAtHighlight()
        #expect(tour.previous == nil)
    }

    @Test func coachStartsAtTheFirstHighlight() {
        var tour = ReviewTour(moveCount: 10, highlights: [3, 7])
        tour.restartAtHighlight()
        #expect(tour.stop == .move(3) && tour.previous == nil)
        tour.advance()
        #expect(tour.previous == .move(3))
        // Die vollständige Analyse beginnt danach wieder bei der Grundstellung.
        tour.restart()
        tour.selection = nil
        #expect(tour.stop == .start)
        tour.advance()
        #expect(tour.stop == .move(0) && tour.previous == .start)
        var empty = ReviewTour(moveCount: 4, highlights: [])
        empty.restartAtHighlight()
        #expect(empty.stop == .end && empty.previous == nil && empty.next == nil)
    }

    @Test func jumpsAndEdges() {
        var tour = ReviewTour(moveCount: 4, highlights: [], selection: [])
        #expect(tour.next == .end)
        tour.show(ply: 99)
        #expect(tour.stop == .move(3) && tour.next == .end)
        tour.show(ply: -1)
        #expect(tour.stop == .start)
        // Highlights außerhalb der Partie dürfen nicht ins Leere führen.
        #expect(ReviewTour(moveCount: 2, highlights: [5], selection: [5]).next == .end)
        #expect(ReviewTour(moveCount: 0, highlights: []).next == .end)
    }
}

@Suite struct MoveFilterTests {
    /// Weiß: stark, Fehler, ungenau. Schwarz: Patzer, gut, bester Zug ohne Not.
    private let review: GameReview = {
        let list: [(MoveJudgement, Double?)] = [(.best, 30), (.blunder, nil), (.mistake, nil), (.good, nil), (.inaccuracy, nil), (.best, 2)]
        return GameReview(moves: list.enumerated().map { ply, entry in
            ReviewedMove(ply: ply, side: ply % 2 == 0 ? .white : .black, san: "", move: ChessMove(uci: ["a2a3", "h7h6", "b2b3", "g7g6", "c2c3", "f7f6"][ply])!,
                         scoreBefore: .centipawns(0), scoreAfter: .centipawns(0), winBefore: 60, winAfter: 50,
                         judgement: entry.0, bestMove: nil, bestLine: [], alternativeLoss: entry.1)
        }, accuracyWhite: 80, accuracyBlack: 60)
    }()

    private func plies(_ kind: MoveFilter.Kind, ownOnly: Bool = false, _ side: Side = .white) -> [Int] {
        MoveFilter(kind, ownOnly: ownOnly).plies(in: review, highlights: [Highlight(ply: 2, kind: .mistake), Highlight(ply: 0, kind: .strength)], side: side)
    }

    @Test func picksMovesByKind() {
        #expect(plies(.all) == Array(0..<6))
        #expect(plies(.highlights) == [0, 2])
        // Auch die des Gegners: Wer nach Fehlern sucht, will beide Seiten sehen.
        #expect(plies(.errors) == [1, 2, 4])
        #expect(plies(.strengths) == [0])
    }

    @Test func ownMovesOnly() {
        #expect(plies(.all, ownOnly: true) == [0, 2, 4])
        #expect(plies(.errors, ownOnly: true) == [2, 4] && plies(.errors, ownOnly: true, .black) == [1])
        #expect(!MoveFilter().isActive && MoveFilter(.all, ownOnly: true).isActive && MoveFilter(.highlights).isActive)
    }
}

private struct FixedAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        // Nach 1. f3 e5 2. g4 steht Weiß vor dem Matt, davor ist alles offen.
        let score: Score = position.moves.count >= 3 ? .mate(1) : .centipawns(0)
        return PositionEvaluation(lines: [EngineLine(score: score, pv: position.moves.count >= 3 ? ["d8h4"] : [], depth: 1)])
    }
}

private actor CountingCoach: ChessCoach {
    private(set) var reports = 0
    private(set) var asked: [CoachQuestion] = []
    private var fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    func recover() { fails = false }

    func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame, player: Side, playerElo: Int) async throws -> CoachMessage {
        asked.append(question)
        if fails { throw CoachError.offline }
        return CoachMessage(text: "Zug \(ply): \(question.text)")
    }

    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport {
        reports += 1
        if fails { throw CoachError.offline }
        return CoachReport(summary: "Von Claude", moments: [CoachMoment(ply: 2, title: "Titel", message: CoachMessage(text: "Moment"))], training: "Übung")
    }
}

@MainActor @Suite struct ReviewSessionTests {
    private func session(_ coach: (any ChessCoach)?, onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws -> ReviewSession {
        let record = GameRecord(opponent: .maia(.small, elo: 1200), playerSide: .white,
                                moves: ["f2f3", "e7e5", "g2g4", "d8h4"].map { ChessMove(uci: $0)! }, outcome: .win(.black, .checkmate))
        return try ReviewSession(record: record, reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: coach, onChange: { onChange($0.record) })
    }

    /// Großzügig, weil alle Tests gleichzeitig laufen und sich den Hauptthread teilen.
    private func wait(_ condition: () -> Bool) async {
        for _ in 0..<2000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func worksWithoutClaude() async throws {
        let session = try session(nil)
        #expect(session.verdict == nil)
        session.startReview()
        await wait { session.state == .done }
        #expect(session.highlights.map(\.ply) == [2])
        #expect(session.verdict != nil)
        #expect((0...4).allSatisfy { session.questions(at: $0).isEmpty })
        #expect(session.plies(matching: MoveFilter(.highlights)) == [2])
        session.tour.restartAtHighlight()
        #expect(session.shownHighlight?.ply == 2)
        #expect(session.shownNote.map { session.shownMoment?.message.text.hasPrefix($0) } == true)
        #expect(session.shownMoment?.message.text.isEmpty == false)
        // Ohne besseren Zug gibt es auch keine Begründung dafür.
        #expect(session.betterMove == nil && session.betterAdvice == nil)
        // Auch Züge ohne Highlight bekommen einen Satz.
        session.tour.show(ply: 1)
        #expect(session.shownHighlight == nil && session.shownMoment?.message.text.isEmpty == false)
        session.requestReport()
        #expect(session.reportState == .idle)
        #expect(session.record.report == nil)
    }

    /// Partien aus dem Brettspeicher haben oft kein Ergebnis. Wer es nachträgt, bekommt ein anderes Fazit.
    @Test func outcomeCanBeEnteredLater() async throws {
        func recorded(_ moves: String) throws -> GameRecord {
            var game = ChessGame(), placements = [Placement.start]
            for move in moves.split(separator: " ") { try game.play(ChessMove(uci: String(move))!); placements.append(game.placement) }
            return GameRecord(try #require(BoardRecording(placements).games().first), importedAt: .now)
        }
        var saved: GameRecord?
        let open = try ReviewSession(record: recorded("f2f3 e7e5 g2g4"), reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: nil) { saved = $0.record }
        open.startReview()
        await wait { open.state == .done }
        #expect(open.canEnterOutcome && open.verdict?.story == .openWorse)
        open.enter(.win(.black, .unknown))
        #expect(open.verdict?.story == .oneMistake && saved?.outcome == .win(.black, .unknown) && saved?.review != nil)
        // Vertippt: Ändern geht auch noch.
        open.enter(.draw(.agreement))
        #expect(open.game.outcome == .draw(.agreement) && open.canEnterOutcome)
        let review = try #require(open.record.review)
        await wait { open.localReport?.summary == review.verdict(for: .white, in: open.game).text }

        let mate = try ReviewSession(record: recorded("f2f3 e7e5 g2g4 d8h4"), reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: nil)
        mate.enter(.draw(.agreement))
        #expect(!mate.canEnterOutcome && mate.game.outcome == .win(.black, .checkmate))
        #expect(try !session(nil).canEnterOutcome, "Was die App selbst aufgezeichnet hat, steht fest")
    }

    @Test func claudeIsAskedOncePerGame() async throws {
        let coach = CountingCoach()
        var saved: GameRecord?
        let session = try session(coach) { saved = $0 }
        session.startReview()
        await wait { session.state == .done }
        #expect(await coach.reports == 0)
        session.requestReport()
        session.requestReport()
        await wait { session.reportState == .done }
        session.requestReport()
        #expect(await coach.reports == 1)
        #expect(saved?.report?.summary == "Von Claude")
        session.tour.restartAtHighlight()
        #expect(session.shownMoment?.message.text == "Moment")
        // Der kurze Hinweis bleibt der der App.
        #expect(session.shownNote?.isEmpty == false && session.shownNote != "Moment")
    }

    /// 1. f3 e5 2. g4 Dh4#: Nur der dritte Halbzug ist ein eigener Fehler, nach dem vierten ist Schluss.
    @Test func offersOnlyQuestionsThatFit() async throws {
        let session = try session(CountingCoach())
        #expect(session.questions(at: 1).isEmpty, "Ohne Auswertung gibt es nichts zu fragen")
        session.startReview()
        await wait { session.state == .done }
        #expect(session.questions(at: 0) == [])
        #expect(session.questions(at: 1) == [.opponentIdea, .keyPoint])
        #expect(session.questions(at: 2) == [.opponentIdea, .keyPoint])
        #expect(session.questions(at: 3) == [.warningSign, .keyPoint])
        #expect(session.questions(at: 4) == [])
    }

    /// 1. e4 d5 2. Dg4 Lxg4 3. a3 Sf6, mit vorgegebener Auswertung: erst gut, dann stellt Weiß die Dame ein.
    private func judged(_ coach: (any ChessCoach)?, side: Side = .white, twoPlayers: Bool = false, queen: MoveJudgement = .blunder) throws -> ReviewSession {
        let moves = "e2e4 d7d5 d1g4 c8g4 a2a3 g8f6".split(separator: " ").map { ChessMove(uci: String($0))! }
        var record = GameRecord(opponent: twoPlayers ? nil : .maia(.small, elo: 1200), playerSide: side, moves: moves, outcome: .win(.black, .resignation))
        let game = try record.game()
        func reviewed(_ ply: Int, _ before: Int, _ after: Int, _ judgement: MoveJudgement, _ best: [String]) -> ReviewedMove {
            let isWhite = ply % 2 == 0, win = { WinProbability.percent(for: .centipawns(isWhite ? $0 : -$0)) }
            let start = ChessGame(fen: game.fen(atPly: ply))!
            return ReviewedMove(ply: ply, side: isWhite ? .white : .black, san: game.moves[ply].san, move: moves[ply], scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                winBefore: win(before), winAfter: win(after), judgement: judgement, bestMove: start.move(san: best[0]), bestLine: best)
        }
        record.review = GameReview(moves: [
            reviewed(0, 30, 30, .best, ["e4", "e5"]), reviewed(1, 30, 60, .good, ["e5", "Nf3"]), reviewed(2, 60, -900, queen, ["exd5", "Qxd5"]),
            reviewed(3, -900, -900, .best, ["Bxg4", "f3"]), reviewed(4, -900, -950, .good, ["f3", "Bd7"]), reviewed(5, -950, -950, .best, ["Nf6", "Nc3"]),
        ], accuracyWhite: 50, accuracyBlack: 95)
        return try ReviewSession(record: record, reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: coach)
    }

    /// Welche Frage vorn steht und wie sie heißt, hängt davon ab, wer gezogen hat und wie gut.
    @Test func questionsFollowMoverAndQuality() throws {
        func texts(_ session: ReviewSession, _ ply: Int) -> [String] { session.openQuestions(at: ply).map { session.text(of: $0, at: ply) } }
        let white = try judged(nil)
        #expect(texts(white, 0).isEmpty)
        #expect(texts(white, 1) == ["Wie antwortet mein Gegner am besten?"])
        #expect(texts(white, 2) == ["Was ist jetzt mein bester Zug?"])
        // Dass der Läufer die Dame schlagen kann, sagt Jess schon von sich aus.
        #expect(texts(white, 3) == ["Was wäre besser gewesen?"])
        // Nach dem letzten Zug geht es nicht weiter.
        #expect(texts(white, 6).isEmpty)
        #expect(texts(try judged(nil, side: .black), 3) == ["Was wäre für meinen Gegner besser gewesen?"])
        #expect(texts(try judged(nil, side: .black, twoPlayers: true), 3) == ["Was wäre für Weiß besser gewesen?"])
        #expect(texts(try judged(nil, queen: .good), 3).first == "Was wäre noch besser gewesen?")
    }

    /// Höchstens drei auf einmal. Was beantwortet ist, macht der nächsten Platz.
    @Test func questionsOfTheModelComeLast() throws {
        let session = try judged(CountingCoach())
        #expect(session.openQuestions(at: 3) == [.better, .coach(.warningSign), .coach(.keyPoint)])
        #expect(session.openQuestions(at: 3, knowsBetter: true).first == .flaw)
        #expect(session.openQuestions(at: 2) == [.reply, .coach(.opponentIdea), .coach(.keyPoint)])
        #expect(session.openQuestions(at: 1) == [.reply, .coach(.keyPoint), .coach(.opponentIdea)])
        #expect(session.openQuestions(at: 1, asked: [.reply]) == [.coach(.keyPoint), .coach(.opponentIdea)])
    }

    @Test func eachQuestionIsAskedOnce() async throws {
        let coach = CountingCoach()
        let session = try session(coach)
        session.startReview()
        await wait { session.state == .done }
        session.ask(.warningSign, at: 3)
        session.ask(.keyPoint, at: 3)
        session.ask(.keyPoint, at: 3)
        // Passt nicht zu diesem Zug.
        session.ask(.opponentIdea, at: 3)
        await wait { session.answers.allSatisfy { $0.message != nil } }
        #expect(session.answers.map(\.question) == [.warningSign, .keyPoint])
        #expect(session.answer(to: .keyPoint, at: 3)?.message?.text == "Zug 2: Worauf kommt es jetzt an?")
        #expect(session.answer(to: .keyPoint, at: 2) == nil)
        #expect(await coach.asked.count == 2)
    }

    @Test func failedQuestionCanBeAskedAgain() async throws {
        let coach = CountingCoach(fails: true)
        let session = try session(coach)
        session.startReview()
        await wait { session.state == .done }
        session.ask(.keyPoint, at: 1)
        await wait { session.answer(to: .keyPoint, at: 1)?.error == .offline }
        await coach.recover()
        session.ask(.keyPoint, at: 1)
        #expect(session.answer(to: .keyPoint, at: 1)?.error == nil)
        await wait { session.answer(to: .keyPoint, at: 1)?.message != nil }
        #expect(session.answers.count == 1)
    }

    @Test func failureKeepsLocalTexts() async throws {
        let session = try session(CountingCoach(fails: true))
        session.startReview()
        await wait { session.state == .done }
        session.requestReport()
        await wait { session.reportState == .failed(.offline) }
        await wait { session.localReport != nil }
        #expect(session.report == session.localReport)
    }

    /// Fazits der ersten Fassung wie „Lxd5 im 14. Zug“ versteht ohne Brett niemand.
    @Test func oldReportWithNotationIsReplaced() async throws {
        let first = try session(nil)
        first.startReview()
        await wait { first.state == .done }
        var record = first.record
        record.report = CoachReport(summary: "Entscheidend war Lxd5 im 14. Zug.", moments: [], training: "Übung")
        let coach = CountingCoach()
        let session = try ReviewSession(record: record, reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: coach)
        #expect(session.reportState == .idle)
        #expect(session.summary == session.verdict?.text)
        session.requestReport()
        await wait { session.reportState == .done }
        #expect(session.summary == "Von Claude")
    }

    /// Zu zweit gehört die Auswertung beiden: dieselbe Rechnung, dasselbe Fazit, aber eigene Highlights und eigene Besprechung.
    @Test func twoPlayersSeeTheirOwnSide() async throws {
        var saved: GameRecord?
        let coach = CountingCoach()
        let moves = ["f2f3", "e7e5", "g2g4", "d8h4"].compactMap(ChessMove.init(uci:))
        let record = GameRecord(opponent: nil, playerSide: .white, moves: moves, outcome: .win(.black, .checkmate))
        let session = try ReviewSession(record: record, reviewer: GameReviewer(analyzer: FixedAnalyzer(), predictor: nil), coach: coach) { saved = $0.record }
        session.startReview()
        while session.state != .done { try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.side == .white)
        #expect(session.highlights.map(\.ply) == [2])
        let verdict = try #require(session.verdict)
        #expect(verdict.text.contains("Zug von Weiß"))
        #expect(session.agenda(for: .white) == "Besprochen wird ein Fehler" && session.agenda(for: .black) != session.agenda(for: .white))
        session.tour.show(ply: 3)
        session.requestReport()
        while session.reportState != .done { try await Task.sleep(for: .milliseconds(5)) }

        session.look(from: .black)
        #expect(session.highlights.allSatisfy { moves.indices.contains($0.ply) && $0.ply % 2 == 1 })
        #expect(session.verdict == verdict && session.ply == 3)
        #expect(session.modelReport == nil && session.reportState == .idle)
        while session.localReport == nil { try await Task.sleep(for: .milliseconds(5)) }
        session.look(from: .white)
        #expect(session.verdict == verdict)
        #expect(session.modelReport != nil && session.reportState == .done)
        #expect(await coach.reports == 1)
        #expect(saved?.report != nil && saved?.opponentReport == nil)
    }

    @Test func theComputerHasNoViewOfItsOwn() throws {
        let session = try session(nil)
        session.look(from: .black)
        #expect(session.side == .white)
    }
}
