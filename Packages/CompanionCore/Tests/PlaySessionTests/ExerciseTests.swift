import Analysis
import BoardLink
import ChessDomain
import EngineKit
import Testing
@testable import PlaySession

private func moves(_ text: String) -> [ChessMove] { text.split(separator: " ").map { ChessMove(uci: String($0))! } }

/// 1. e4 d5 2. a3: Bis dahin steht Weiß klar besser, danach ist alles ausgeglichen. Bewertungen aus Sicht der Seite am Zug.
private actor ScriptedAnalyzer: PositionAnalyzer {
    private(set) var asked: [[String]] = []
    private var fails = false
    func fail(_ fails: Bool) { self.fails = fails }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        asked.append(position.moves)
        if fails { throw EngineError.failed("Test") }
        let (score, pv): (Int, String) = switch position.moves {
        case ["e2e4", "d7d5"]: (300, "e4d5 d8d5 b1c3")
        case ["e2e4", "d7d5", "a2a3"]: (0, "d5e4")
        case ["e2e4", "d7d5", "b1c3"]: (-290, "d5e4")
        case ["e2e4", "d7d5", "d1g4"]: (700, "c8g4")
        default: (0, position.moves.isEmpty ? "e2e4" : "d7d5")
        }
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(score), pv: pv.split(separator: " ").map(String.init), depth: 1)])
    }
}

/// C15: Fehler selbst lösen.
@MainActor @Suite struct ExerciseTests {
    private let analyzer = ScriptedAnalyzer()
    private let board = SimulatedBoard()
    private let hub: BoardHub

    init() { hub = BoardHub(connection: board) }

    private func reviewed() async throws -> ReviewSession {
        let record = GameRecord(opponent: .maia(.small, elo: 1200), playerSide: .white, moves: moves("e2e4 d7d5 a2a3"), outcome: .win(.black, .resignation))
        let session = try ReviewSession(record: record, reviewer: GameReviewer(analyzer: analyzer, predictor: nil), coach: nil, board: hub)
        session.startReview()
        await eventually("ausgewertet") { session.state == .done }
        return session
    }

    @Test func onlyMistakesAreExercises() async throws {
        let session = try await reviewed()
        #expect((0...3).filter { session.exercise(at: $0) != nil } == [3])
        let exercise = try #require(session.exercise(at: 3))
        #expect(exercise === session.exercise(at: 3), "Zurückblättern behält den Stand")
        #expect(exercise.position.uciMoves == ["e2e4", "d7d5"] && !exercise.position.isOver)
        #expect(!exercise.legalMoves(from: Square("e4")!).isEmpty)
    }

    @Test func bestMoveIsKnownWithoutAsking() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        let before = await analyzer.asked.count
        exercise.play(ChessMove(uci: "e4d5")!)
        guard case .solved(let move, _) = exercise.state else { return #expect(Bool(false), "\(exercise.state)") }
        #expect(move == exercise.best && exercise.isOver)
        #expect(await analyzer.asked.count == before)
        #expect(exercise.legalMoves(from: Square("e4")!).isEmpty)
        exercise.retry()
        exercise.reveal()
        #expect(exercise.state == .solved(move, { if case .solved(_, let message) = exercise.state { message } else { .init(text: "") } }()))
    }

    @Test func wrongThenHintThenNearlyBest() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        exercise.play(ChessMove(uci: "d1g4")!)
        #expect(exercise.state == .checking(ChessMove(uci: "d1g4")!))
        await eventually("geprüft") { if case .wrong = exercise.state { true } else { false } }
        #expect(!exercise.isOver && exercise.legalMoves(from: Square("e4")!).isEmpty)
        exercise.showHint()
        #expect(exercise.hint != nil)
        exercise.retry()
        #expect(exercise.state == .searching && exercise.hint != nil)
        exercise.play(ChessMove(uci: "b1c3")!)
        await eventually("gelöst") { exercise.isOver }
        #expect(await analyzer.asked.last == ["e2e4", "d7d5", "b1c3"])
    }

    @Test func solutionAndEngineFailure() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        await analyzer.fail(true)
        exercise.play(ChessMove(uci: "b1c3")!)
        await eventually("ohne Urteil") { exercise.state == .unchecked(ChessMove(uci: "b1c3")!) }
        exercise.retry()
        // Unerlaubtes zählt nicht als Versuch.
        exercise.play(ChessMove(uci: "e4e6")!)
        #expect(exercise.state == .searching)
        exercise.play(ChessMove(uci: "h2h3")!)
        exercise.reveal()
        #expect(exercise.state == .revealed && exercise.isOver)
        // Die abgebrochene Prüfung meldet sich nicht mehr.
        try await Task.sleep(for: .milliseconds(50))
        #expect(exercise.state == .revealed)
    }

    @Test func boardShowsWhatWasAskedFor() async throws {
        let session = try await reviewed()
        func uci(_ showing: ReviewSession.Showing) -> String? { session.position(at: 3, showing).lastMove?.move.uci }
        #expect(session.position(at: 3).placement == session.game.placement)
        #expect(uci(.better) == "e4d5")
        #expect(uci(.attempt(ChessMove(uci: "b1c3")!)) == "b1c3")
        #expect(session.position(at: 2, .better).placement == session.position(at: 2).placement, "Ohne besseren Zug bleibt es beim gespielten")
        #expect(!session.position(at: 3).isOver, "Aufgegeben ist nicht zu Ende gespielt")
    }

    /// Auf Wunsch am echten Brett: aufbauen, ziehen, nach dem Fehlversuch zurückstellen und gleich den nächsten Zug probieren.
    @Test func solvesOnTheBoard() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        exercise.moveToBoard()
        #expect(!exercise.isOnBoard, "Ohne Brett geht es nicht")
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        #expect(hub.litSquares.isEmpty)
        exercise.moveToBoard()
        #expect(exercise.isOnBoard && hub.isSettingUp)
        board.set(exercise.position.placement)
        await eventually("aufgebaut") { !hub.isSettingUp }
        board.move(from: Square("d1")!, to: Square("g4")!)
        await eventually("falsch") { if case .wrong = exercise.state { true } else { false } }
        await eventually("leuchtet") { hub.litSquares.contains(Square("d1")!) }
        board.move(from: Square("g4")!, to: Square("d1")!)
        await eventually("zurückgestellt") { hub.litSquares.isEmpty }
        if case .wrong = exercise.state {} else { #expect(Bool(false), "Die Erklärung bleibt stehen") }
        board.lift(Square("d5")!)
        board.move(from: Square("e4")!, to: Square("d5")!)
        await eventually("gelöst") { exercise.isOver }
        #expect(!exercise.isOnBoard && hub.litSquares.isEmpty)
    }

    @Test func leavingFreesTheBoard() async throws {
        let session = try await reviewed()
        let exercise = try #require(session.exercise(at: 3))
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        exercise.moveToBoard()
        await eventually("leuchtet") { !hub.litSquares.isEmpty }
        session.cancel()
        #expect(!exercise.isOnBoard && hub.litSquares.isEmpty)
        await eventually("dunkel") { board.leds == .off }
    }

    /// Am Brett probiert und es sich anders überlegt: Dort geht das Licht aus, auf dem Bildschirm geht es weiter.
    @Test func changesMindAboutTheBoard() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        exercise.moveToBoard()
        await eventually("leuchtet") { !board.leds.squares.isEmpty }
        exercise.leaveBoard()
        await eventually("dunkel") { board.leds == .off }
        #expect(!exercise.isOnBoard && !hub.isSettingUp && hub.state.isConnected && exercise.state == .searching)
        // Was auf dem Brett steht, zählt nicht mehr.
        board.set(exercise.position.placement)
        board.move(from: Square("d1")!, to: Square("g4")!)
        try await Task.sleep(for: .milliseconds(400))
        #expect(exercise.state == .searching && board.leds == .off)
        exercise.play(ChessMove(uci: "e4d5")!)
        #expect(exercise.isOver)
    }

    /// Ist die App nicht zu sehen, bleibt das Brett dunkel. Danach geht es weiter, wo man war, auch nach einem Fehlversuch.
    @Test func boardIsDarkInTheBackground() async throws {
        let exercise = try #require(try await reviewed().exercise(at: 3))
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        exercise.setInBackground(true)
        exercise.setInBackground(false)
        #expect(hub.litSquares.isEmpty, "Nur wer am Brett sucht, bekommt es zurück")
        board.set(exercise.position.placement)
        await eventually("steht") { hub.placement == exercise.position.placement }
        exercise.moveToBoard()
        board.move(from: Square("d1")!, to: Square("g4")!)
        await eventually("geprüft") { board.leds.squares.contains(Square("d1")!) }
        #expect(exercise.isRejected)
        exercise.setInBackground(true)
        await eventually("dunkel") { board.leds == .off }
        #expect(exercise.isOnBoard)
        exercise.setInBackground(false)
        await eventually("leuchtet wieder") { board.leds.squares.contains(Square("d1")!) }
        board.move(from: Square("g4")!, to: Square("d1")!)
        await eventually("zurückgestellt") { board.leds == .off }
        exercise.setInBackground(true)
        exercise.leaveBoard()
        exercise.setInBackground(false)
        #expect(!exercise.isOnBoard && hub.litSquares.isEmpty)
    }

    /// Eine Partie, die sich über die Aufgabe legt, behält das Brett, auch wenn die Besprechung erst danach verschwindet.
    @Test func gameTakesTheBoardOver() async throws {
        let session = try await reviewed()
        let exercise = try #require(session.exercise(at: 3))
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        exercise.moveToBoard()
        session.leaveBoard()
        hub.attach(try ChessGame(moves: moves("e2e4 e7e5")), playerSide: .white) { _ in }
        #expect(hub.isSettingUp)
        exercise.leaveBoard()
        #expect(hub.isSettingUp)
        await eventually("leuchtet") { !board.leds.squares.isEmpty }
    }
}

/// P15: aus der Auswertung weiterspielen.
@MainActor @Suite struct ContinuedGameTests {
    private actor Computer: MoveProvider {
        func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
            try #require(ChessGame(startFEN: position.startFEN, moves: position.moves.compactMap(ChessMove.init(uci:))).legalMoves.first)
        }
    }

    private func position(_ text: String) throws -> ChessGame { try ChessGame(moves: moves(text)) }

    @Test func startsWhereTheOtherGameStood() async throws {
        let start = try position("e2e4 d7d5 e4d5")
        let record = GameRecord(continuing: start, as: .white, against: .maia(.small, elo: 1200))
        #expect(record.continuedFrom == 2 && record.moves.isEmpty && !record.isInterrupted)
        #expect(GameRecord(opponent: nil, playerSide: .white).continuedFrom == nil)
        let session = try GameSession(record: record, opponent: Computer())
        #expect(session.game.placement == start.placement)
        session.start()
        await eventually("Computer zieht zuerst") { session.game.moves.count == 1 && session.phase == .playerToMove }
        #expect(!session.canTakeBack)
        #expect(session.play(try #require(session.game.legalMoves.first)))
        await eventually("Antwort") { session.game.moves.count == 3 }
        session.takeBack()
        #expect(session.game.moves.count == 1)
        #expect(try session.record.pgn(playerName: "Ich").contains("[FEN \"\(start.fen)\"]"))
        session.pause()
    }

    /// Vor dem ersten Zug muss die Stellung auf dem Brett stehen, auch wenn noch nichts gezogen ist.
    @Test func boardIsSetUpFirst() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let start = try position("e2e4 d7d5")
        let session = try GameSession(record: GameRecord(continuing: start, as: .white, against: .maia(.small, elo: 1200)), opponent: Computer(), board: hub)
        session.start()
        #expect(session.phase == .settingUp)
        await eventually("Anleitung") { BoardGuide.text(for: hub.status, game: session.game) != nil }
        board.set(start.placement)
        await eventually("es geht los") { session.phase == .playerToMove }
        session.pause()
    }

    /// Kurz nach Zug 20 beginnt keine Eröffnung mehr.
    @Test func phaseFollowsTheMoveNumber() throws {
        let fen = "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 21"
        let game = try ChessGame(startFEN: fen, moves: moves("c1g5"))
        let move = ReviewedMove(ply: 0, side: .white, san: "Bg5", move: moves("c1g5")[0], scoreBefore: .centipawns(400), scoreAfter: .centipawns(-400), winBefore: 80, winAfter: 20,
                                judgement: .blunder, bestMove: nil, bestLine: [])
        var over = game
        over.resign(.white)
        let text = GameReview(moves: [move], accuracyWhite: 0, accuracyBlack: 100).verdict(for: .white, in: over).text
        #expect(text.contains("im Mittelspiel"), "\(text)")
    }
}
