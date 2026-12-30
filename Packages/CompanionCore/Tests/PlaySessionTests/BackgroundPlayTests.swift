import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct Reply: MoveProvider {
    var move = "e7e5"
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { ChessMove(uci: move)! }
}

/// Scheitert beim ersten Mal, wie eine Suche, die iOS mittendrin angehalten hat.
private actor FailingOnce: MoveProvider {
    private var hasFailed = false
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        guard hasFailed else {
            hasFailed = true
            throw EngineError.failed("Zeitüberschreitung")
        }
        return ChessMove(uci: "e7e5")!
    }
}

/// Bewertet 2. Dg4 als Verlust der Dame.
private struct QueenLoss: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let line = position.moves.last == "d1g4" ? EngineLine(score: .centipawns(900), pv: ["c8g4", "f2f3"], depth: 10)
            : EngineLine(score: .centipawns(60), pv: ["e4d5", "d8d5"], depth: 10)
        return PositionEvaluation(lines: [line])
    }
}

/// P19: Am Brett geht die Partie weiter, wenn das Gerät gesperrt oder eine andere App offen ist.
@MainActor @Suite struct BackgroundPlayTests {
    private let board: SimulatedBoard
    private let hub: BoardHub

    init() {
        board = SimulatedBoard()
        hub = BoardHub(connection: board)
    }

    /// Das Brett steht schon richtig, wenn die Partie beginnt.
    private func start(_ moves: String = "", computer: Bool = true, opponent: any MoveProvider = Reply(), analyzer: (any PositionAnalyzer)? = nil,
                       control: TimeControl? = nil, clock: GameClock? = nil, thinkTime: ThinkTime = .none, nudgePatience: Duration = .seconds(7)) async throws -> GameSession {
        var record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: .white,
                                moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! }, timeControl: control)
        if let clock { record.clock = clock }
        board.set(try record.game().placement)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        let session = try GameSession(record: record, opponent: opponent, analyzer: analyzer, isLiveCoachOn: { _, _ in analyzer != nil },
                                      board: hub, thinkTime: thinkTime, nudgePatience: nudgePatience)
        session.start()
        return session
    }

    private func move(_ move: String) {
        let move = ChessMove(uci: move)!
        board.move(from: move.from, to: move.to)
    }

    /// Hält den Main Actor an, wie iOS die ganze App.
    private func freeze() { Thread.sleep(forTimeInterval: 0.15) }

    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    @Test func gameGoesOnAtTheBoard() async throws {
        let session = try await start("e2e4 e7e5", opponent: Reply(move: "b8c6"), control: TimeControl(minutes: 5))
        session.setInBackground(true)
        #expect(session.clock.running == .white)
        move("g1f3")
        await eventually("Antwort") { session.game.uciMoves == ["e2e4", "e7e5", "g1f3", "b8c6"] }
        #expect(session.clock.running == .white)
        session.pause()
    }

    /// Ohne Verbindung kann im Hintergrund niemand ziehen.
    @Test func clockStopsWhileTheBoardIsGone() async throws {
        let session = try await start("e2e4 e7e5")
        session.setInBackground(true)
        board.loseConnection()
        await eventually("steht") { session.clock.running == nil }
        await board.connect()
        await eventually("läuft wieder") { session.clock.running == .white }
        board.loseConnection()
        await eventually("steht wieder") { session.clock.running == nil }
        // Auf dem Bildschirm lässt sich auch ohne Brett ziehen.
        session.setInBackground(false)
        #expect(session.clock.running == .white)
        session.pause()
    }

    /// iOS hält die App an, bis das Brett sich meldet. Der Zug danach kommt womöglich vor dem Wecker der Uhr dran.
    @Test func aMoveAfterTheTimeIsUpDoesNotCount() async throws {
        let session = try await start("e2e4 e7e5", clock: GameClock(control: TimeControl(minutes: 1), white: .milliseconds(59_900)))
        freeze()
        #expect(!session.play(ChessMove(uci: "g1f3")!))
        #expect(session.phase == .over(.win(.black, .timeout)))
        #expect(session.game.moves.count == 2)
    }

    @Test func aTakeBackAfterTheTimeIsUpDoesNotCount() async throws {
        let session = try await start("e2e4 e7e5", computer: false, clock: GameClock(control: TimeControl(minutes: 1), white: .milliseconds(59_900)))
        freeze()
        session.takeBack()
        #expect(session.phase == .over(.win(.black, .timeout)))
        #expect(session.game.moves.count == 2)
    }

    /// Wach ist die App nur ein paar Sekunden je Signal vom Brett.
    /// Gemessen an derselben Partie im Vordergrund: Auf vollen Rechnern kommen beide Antworten gleich viel später.
    @Test func opponentHurriesInTheBackground() async throws {
        func session() async throws -> GameSession {
            try await start("e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1 g8f6", opponent: Reply(move: "d7d6"), thinkTime: ThinkTime(pace: .relaxed))
        }
        let calm = try await session(), hurried = try await session()
        hurried.setInBackground(true)
        // Ohne Eile dauert es bei diesem Tempo mindestens 3 s, mit Eile höchstens 2.
        #expect(calm.play(ChessMove(uci: "d2d3")!))
        #expect(hurried.play(ChessMove(uci: "d2d3")!))
        await eventually("Antwort") { hurried.game.moves.count == 10 }
        #expect(calm.game.moves.count == 9)
        calm.pause()
        hurried.pause()
    }

    @Test func coachHoldsTheOpponentOnlyBriefly() async throws {
        let session = try await start("e2e4 d7d5", opponent: Reply(move: "c8g4"), analyzer: QueenLoss(), nudgePatience: .seconds(60))
        session.setInBackground(true)
        move("d1g4")
        await eventually("Coach meldet sich") { session.phase == .coachInterrupts }
        #expect(session.isBusy)
        #expect(session.liveGame.isFromCoach && session.liveGame.detail == session.talk?.teaser)
        await eventually("Antwort") { session.game.moves.count == 4 }
        #expect(!session.isBusy)
        await eventually("Zug des Gegners leuchtet") { if case .executeOpponentMove = hub.status { true } else { false } }
        move("c8g4")
        await eventually("nachgezogen") { hub.status == .inSync }
        #expect(session.talk != nil && !session.liveGame.isFromCoach)
        session.pause()
    }

    @Test func opponentTriesAgainOnReturn() async throws {
        let session = try await start(opponent: FailingOnce())
        session.setInBackground(true)
        #expect(session.play(ChessMove(uci: "e2e4")!))
        await eventually("gescheitert") { if case .opponentFailed = session.phase { true } else { false } }
        session.setInBackground(false)
        await eventually("Antwort") { session.game.moves.count == 2 }
        session.pause()
    }

    /// Angehalten in der dunklen Phase bliebe das Brett dunkel.
    @Test func ledsStaySteadyInTheBackground() async throws {
        hub.options.blinksOpponentMove = true
        let session = try await start()
        move("e2e4")
        let lit = LEDPattern([Square("e7")!, Square("e5")!])
        await eventually("blinkt") { board.ledPatterns.contains(lit) && board.leds == .off && session.game.moves.count == 2 }
        session.setInBackground(true)
        await eventually("leuchtet") { board.leds == lit }
        let count = board.ledPatterns.count
        try await Task.sleep(for: .milliseconds(1500))
        #expect(board.ledPatterns.count == count)
        session.setInBackground(false)
        await eventually("blinkt wieder") { board.leds == .off }
        session.pause()
        await eventually("aus") { board.leds == .off }
    }

    /// Ein verlassenes Spiel darf dem nächsten nichts hinterlassen.
    @Test func leavingEndsTheBackground() async throws {
        hub.options.blinksOpponentMove = true
        let old = try await start("e2e4 e7e5")
        old.setInBackground(true)
        old.pause()
        board.set(.start)
        let session = try await start()
        move("e2e4")
        await eventually("blinkt") { session.game.moves.count == 2 && board.ledPatterns.suffix(3).contains(.off) && board.ledPatterns.suffix(3).contains { $0 != .off } }
        session.pause()
    }
}

/// Was die Live-Aktivität zeigt.
@MainActor @Suite struct LiveGameTests {
    private let board = SimulatedBoard()

    private func session(_ moves: String = "", computer: Bool = true, side: Side = .white, names: PlayerNames? = nil, control: TimeControl? = nil,
                         outcome: GameOutcome? = nil, hub: BoardHub? = nil) throws -> GameSession {
        let record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: side, names: names,
                                moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! }, outcome: outcome, timeControl: control)
        return try GameSession(record: record, opponent: Reply(), board: hub, thinkTime: .none)
    }

    private func connected(_ placement: Placement) async -> BoardHub {
        board.set(placement)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually { hub.placement != nil }
        return hub
    }

    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen")
    }

    @Test func showsWhoseTurnItIsAndBothClocks() throws {
        let session = try session("e2e4 e7e5", control: TimeControl(minutes: 5))
        session.start()
        let live = session.liveGame
        #expect(live.title == "Dein Zug")
        #expect(live.detail == "Zuletzt: Bauer nach e5")
        #expect(live.piece == Piece(.black, .pawn))
        #expect(live.players.map(\.side) == [.white, .black])
        #expect(live.players.map(\.name) == [session.name(of: .white), session.name(of: .black)])
        #expect(live.players[1].time == .stopped("5:00"))
        guard case .down(let end) = live.players[0].time else { return #expect(Bool(false), "Die eigene Uhr läuft") }
        #expect(abs(end.timeIntervalSinceNow - 300) < 2)
        #expect(live.timeIsUp == end)
        #expect(!live.isOver && !live.isFromCoach)
        session.pause()
    }

    /// Du stehst immer zuerst, wie auf der großen Uhr.
    @Test func ownSideComesFirst() throws {
        #expect(try session("e2e4", side: .black).liveGame.players.map(\.side) == [.black, .white])
    }

    @Test func withoutLimitTheClockCountsUp() throws {
        let session = try session("e2e4 e7e5")
        session.start()
        guard case .up(let start) = session.liveGame.players[0].time else { return #expect(Bool(false), "Die eigene Uhr läuft") }
        #expect(abs(start.timeIntervalSinceNow) < 2)
        #expect(session.liveGame.timeIsUp == nil)
        session.pause()
    }

    /// Sonst gäbe es für jede angehobene Figur eine neue Nachricht an iOS.
    @Test func staysTheSameWhileNothingHappens() async throws {
        let session = try session("e2e4 e7e5", control: TimeControl(minutes: 5))
        session.start()
        let before = session.liveGame
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.liveGame == before)
        session.pause()
    }

    @Test func namesTheMoveToMakeOnTheBoard() async throws {
        let hub = await connected(.start)
        let session = try session(hub: hub)
        session.start()
        #expect(session.liveGame.title == "Dein Zug")
        #expect(session.liveGame.piece == Piece(.white, .king))
        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually { if case .executeOpponentMove = hub.status { true } else { false } }
        let live = session.liveGame
        #expect(live.title == "Bauer e7 nach e5")
        #expect(live.piece == Piece(.black, .pawn))
        session.pause()
    }

    /// Die fehlende Figur nennt schon der Text, das Bild der zuletzt gezogenen führte in die Irre.
    @Test func wrongPositionShowsNoMovedPiece() async throws {
        let game = try ChessGame(moves: ["e2e4", "e7e5"].map { ChessMove(uci: $0)! })
        let hub = await connected(game.placement)
        let session = try session("e2e4 e7e5", hub: hub)
        session.start()
        board.lift(Square("a1")!)
        board.lift(Square("h1")!)
        await eventually { if case .mismatch = hub.status { true } else { false } }
        #expect(session.liveGame.piece == nil)
        session.pause()
    }

    @Test func saysThatTheBoardIsGone() async throws {
        let hub = await connected(.start)
        let session = try session(hub: hub)
        session.start()
        board.loseConnection()
        await eventually { !hub.state.isConnected }
        #expect(session.liveGame.title == "Brett getrennt")
        session.pause()
    }

    @Test func endsWithTheResult() throws {
        let won = try session("e2e4 e7e5", outcome: .win(.white, .resignation))
        won.start()
        #expect(won.liveGame.isOver)
        #expect(won.liveGame.title == "Gewonnen")
        #expect(won.liveGame.detail == "Dein Gegner hat nach einem Zug aufgegeben")
        #expect(won.liveGame.piece == Piece(.white, .king))
        let two = try session("e2e4 e7e5", computer: false, names: PlayerNames(white: "Anna", black: "Ben"), outcome: .win(.black, .resignation))
        two.start()
        #expect(two.liveGame.title == "Ben gewinnt")
        #expect(two.liveGame.piece == Piece(.black, .king))
    }

    /// Gefeiert wird, wer vor diesem Gerät sitzt: gegen den Computer nur du, zu zweit beide.
    @Test func celebratesWhoWinsHere() throws {
        func isWonHere(computer: Bool, _ outcome: GameOutcome?) throws -> Bool {
            let session = try session("e2e4 e7e5", computer: computer, outcome: outcome)
            session.start()
            defer { session.pause() }
            return session.isWonHere
        }
        #expect(try isWonHere(computer: true, .win(.white, .resignation)))
        #expect(try !isWonHere(computer: true, .win(.black, .resignation)))
        #expect(try isWonHere(computer: false, .win(.white, .resignation)))
        #expect(try isWonHere(computer: false, .win(.black, .resignation)))
        #expect(try !isWonHere(computer: false, .draw(.agreement)))
        #expect(try !isWonHere(computer: false, nil))
    }

    @Test func survivesTheWayToTheLockScreen() throws {
        let session = try session("e2e4 e7e5", control: TimeControl(minutes: 5))
        session.start()
        let live = session.liveGame
        #expect(try JSONDecoder().decode(LiveGame.self, from: JSONEncoder().encode(live)) == live)
        session.pause()
    }
}
