import Analysis
import BoardLink
import ChessDomain
import EngineKit
import Foundation
import LichessKit
import Synchronization
import Testing
@testable import PlaySession

func recordTimeout(_ what: String) { Issue.record("Zeit abgelaufen: \(what)") }

private let stream = "/api/board/game/stream/g1"

/// Zählt, wie oft jemand Computerhilfe wollte.
private final class Helper: MoveProvider, PositionAnalyzer {
    let asked = Mutex(0)
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        asked.withLock { $0 += 1 }
        throw EngineError.noLegalMove
    }
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        asked.withLock { $0 += 1 }
        return PositionEvaluation(lines: [])
    }
}

@MainActor private final class Table {
    let server = FakeLichess()
    let helper = Helper()
    let session: GameSession
    private(set) var saved: GameRecord?

    init(side: Side = .white, moves: [String] = [], greeting: String? = FakeLichess.full(), board: BoardHub? = nil) throws {
        if let greeting { server.greet(stream, greeting) }
        var record = GameRecord(online: OnlineGame(id: "g1", opponentName: "Anna", opponentRating: 1520, isFriend: true), playerSide: side)
        record.moves = moves.map { ChessMove(uci: $0)! }
        let online = OnlinePlay(game: record.online!, side: side, client: server.client, retryDelay: .milliseconds(10))
        var save: (GameRecord) -> Void = { _ in }
        session = try GameSession(record: record, opponent: helper, analyzer: helper, isLiveCoachOn: { _, _ in true }, board: board, remote: online) { save($0.record) }
        save = { [weak self] in self?.saved = $0 }
        session.start()
    }

    func play(_ move: String) -> Bool { session.play(ChessMove(uci: move)!) }
    func push(_ line: String) { server.push(stream, line) }
    var moves: [String] { session.game.uciMoves }
    func reach(_ phase: GameSession.Phase) async { await eventually("\(phase), ist \(session.phase)") { session.phase == phase } }
}

@MainActor @Suite struct OnlineGameTests {
    @Test func movesGoBackAndForth() async throws {
        let table = try Table()
        #expect(table.session.phase == .connecting)
        #expect(!table.play("e2e4"))
        await table.reach(.playerToMove)
        #expect(table.play("e2e4"))
        #expect(table.session.phase == .opponentThinking)
        await eventually("Zug gesendet") { table.server.requests.contains("POST /api/board/game/g1/move/e2e4") }
        table.push(FakeLichess.state("e2e4"))
        table.push(FakeLichess.state("e2e4 e7e5"))
        await table.reach(.playerToMove)
        #expect(table.moves == ["e2e4", "e7e5"])
        #expect(table.saved?.moves.count == 2 && table.saved?.lichessURL?.absoluteString == "https://lichess.org/g1")
        #expect(table.session.name(of: .black) == "Anna" && table.session.name(of: .white) == "Du")
    }

    /// Lichess verbietet Computerhilfe, auch im Hintergrund.
    @Test func noComputerHelp() async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        #expect(!table.session.hasCoach && !table.session.canHandOver && !table.session.canTakeBack)
        table.session.requestHint()
        table.session.letHumanTakeOver()
        #expect(table.play("e2e4"))
        table.push(FakeLichess.state("e2e4 e7e5"))
        await table.reach(.playerToMove)
        try await Task.sleep(for: .milliseconds(50))
        #expect(table.helper.asked.withLock { $0 } == 0)
        #expect(table.session.talk == nil && !table.session.isTwoPlayer)
    }

    /// Eine Meldung, die vor dem eigenen Zug losging, nimmt ihn nicht zurück.
    @Test func lateStateKeepsThePendingMove() async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        _ = table.play("e2e4")
        table.push(FakeLichess.state("", more: #","bdraw":true"#))
        await eventually("Angebot") { table.session.online?.offer == .draw }
        #expect(table.moves == ["e2e4"] && table.session.phase == .opponentThinking)
    }

    @Test func moveIsSentAgainAfterAnOutage() async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        table.server.setOffline(true)
        table.server.close(stream, dropped: true)
        _ = table.play("e2e4")
        await eventually("zwei Versuche") { table.server.count("POST /api/board/game/g1/move/e2e4") >= 2 }
        #expect(table.session.online?.isConnected == false && table.moves == ["e2e4"])
        #expect(table.session.exits.dropFirst().map(\.detail) == ["Sobald Lichess wieder erreichbar ist", "Sobald Lichess wieder erreichbar ist"])
        table.server.setOffline(false)
        await eventually("wieder verbunden") { table.session.online?.isConnected == true }
        #expect(table.moves == ["e2e4"])
        table.push(FakeLichess.state("e2e4 c7c5"))
        await table.reach(.playerToMove)
        #expect(table.moves == ["e2e4", "c7c5"])
    }

    @Test func rejectedMoveIsUndone() async throws {
        let table = try Table()
        table.server.answer("/api/board/game/g1/move/e2e4", 400)
        await table.reach(.playerToMove)
        _ = table.play("e2e4")
        await eventually("Zug weg") { table.moves.isEmpty }
        #expect(table.session.online?.problem == .moveRejected && table.session.phase == .playerToMove)
    }

    /// Der erste Versuch kam an, nur die Antwort ging verloren. Die Wiederholung lehnt Lichess ab, der Zug gilt trotzdem.
    @Test func rejectedRepetitionKeepsTheMove() async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        table.server.answer("/api/board/game/g1/move/e2e4", 503, 400)
        table.server.greet(stream, FakeLichess.full("e2e4"))
        _ = table.play("e2e4")
        await eventually("neu verbunden") { table.server.count("GET \(stream)") == 2 && table.session.online?.isConnected == true }
        try await Task.sleep(for: .milliseconds(30))
        #expect(table.moves == ["e2e4"] && table.session.online?.problem == nil)
    }

    @Test func clockFollowsLichess() async throws {
        let table = try Table(moves: ["e2e4"], greeting: FakeLichess.full("e2e4", white: 600_000))
        await table.reach(.opponentThinking)
        #expect(table.session.clock.running == nil, "vor dem ersten Zug beider steht die Uhr")
        table.push(FakeLichess.state("e2e4 e7e5", white: 480_000, black: 601_500))
        await table.reach(.playerToMove)
        let now = ContinuousClock.now
        #expect(table.session.clock.running == .white)
        #expect(table.session.clock.reading(.black, now: now) == .milliseconds(601_500))
        #expect(table.session.clock.reading(.white, now: now) <= .seconds(480))
        table.session.holdClock()
        table.session.setInBackground(true)
        #expect(table.session.clock.running == .white && !table.session.isClockHeld)
        table.session.setInBackground(false)
        await eventually("frischer Stand nach dem Hintergrund") { table.server.count("GET \(stream)") == 2 }
    }

    @Test func lichessDecidesAboutTime() async throws {
        let table = try Table(greeting: FakeLichess.full("e2e4 e7e5", white: 20))
        await table.reach(.playerToMove)
        try await Task.sleep(for: .milliseconds(60))
        #expect(table.session.phase == .playerToMove)
        table.push(FakeLichess.state("e2e4 e7e5", white: 0, status: "outoftime", more: #","winner":"black""#))
        await table.reach(.over(.win(.black, .timeout)))
        #expect(table.saved?.outcome == .win(.black, .timeout))
    }

    @Test(arguments: [
        ("resign", #","winner":"white""#, GameOutcome.win(.white, .resignation)), ("draw", "", .draw(.agreement)),
        ("timeout", #","winner":"white""#, .win(.white, .abandoned)), ("outoftime", "", .draw(.timeout)),
        ("cheat", #","winner":"white""#, .win(.white, .unknown)),
    ])
    func endings(status: String, more: String, outcome: GameOutcome) async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        table.push(FakeLichess.state("e2e4 e7e5", status: status, more: more))
        table.server.close(stream)
        await table.reach(.over(outcome))
        try await Task.sleep(for: .milliseconds(40))
        #expect(table.server.count("GET \(stream)") == 1, "nach dem Ende wird nicht neu verbunden")
    }

    @Test func ownMateEndsTheGame() async throws {
        let table = try Table(greeting: FakeLichess.full("e2e4 e7e5 f1c4 b8c6 d1h5 g8f6"))
        await table.reach(.playerToMove)
        #expect(table.play("h5f7"))
        #expect(table.session.phase == .over(.win(.white, .checkmate)))
        await eventually("gesendet") { table.server.requests.contains("POST /api/board/game/g1/move/h5f7") }
    }

    /// Bei Lichess geht es nach dreimaliger Wiederholung weiter, bis jemand Remis verlangt.
    @Test func repetitionDoesNotEndTheGame() async throws {
        let shuffle = "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8"
        let table = try Table(greeting: FakeLichess.full(shuffle))
        await table.reach(.playerToMove)
        #expect(table.session.game.drawReason == .repetition)
        #expect(table.play("e2e4"))
        table.push(FakeLichess.state(shuffle + " e2e4 e7e5"))
        await table.reach(.playerToMove)
        let record = try #require(table.saved)
        #expect(try record.game().moves.count == 10, "lässt sich wieder laden")
        table.push(FakeLichess.state(shuffle, status: "draw"))
        await table.reach(.over(.draw(.repetition)))
    }

    @Test func abort() async throws {
        let table = try Table()
        var isGone = false
        table.session.onAbort = { isGone = true }
        await table.reach(.playerToMove)
        #expect(table.session.canAbort)
        #expect(table.session.exits.map(\.title) == ["Später weiterspielen", "Remis anbieten", "Partie abbrechen"])
        #expect(table.session.exits.map(\.isEnabled) == [true, false, true])
        #expect(table.session.exits[1].detail == "Sobald ihr beide gezogen habt")
        table.session.online?.abort()
        await eventually("gesendet") { table.server.requests.contains("POST /api/board/game/g1/abort") }
        table.push(FakeLichess.state("", status: "aborted"))
        await table.reach(.aborted)
        #expect(isGone && !table.session.canAbort)
    }

    /// Wer online weggeht, muss wissen, dass seine Zeit weiterläuft.
    @Test func leavingKeepsTheClockRunning() async throws {
        let table = try Table(greeting: FakeLichess.full("e2e4 e7e5"))
        await table.reach(.playerToMove)
        #expect(table.session.exits.map(\.title) == ["Später weiterspielen", "Remis anbieten", "Aufgeben"])
        #expect(table.session.exits.first?.detail == "Deine Uhr läuft bei Lichess weiter")
        #expect(table.session.exits.map(\.isEnabled) == [true, true, true])
    }

    @Test func takebackShortensTheGame() async throws {
        let table = try Table(greeting: FakeLichess.full("e2e4 e7e5"))
        await table.reach(.playerToMove)
        table.push(FakeLichess.state("e2e4 e7e5", more: #","btakeback":true"#))
        await eventually("Bitte") { table.session.online?.offer == .takeback }
        table.session.online?.answer(true)
        await eventually("gesendet") { table.server.requests.contains("POST /api/board/game/g1/takeback/yes") }
        table.push(FakeLichess.state("e2e4"))
        await table.reach(.opponentThinking)
        #expect(table.moves == ["e2e4"] && table.session.online?.offer == nil)
    }

    @Test func opponentGone() async throws {
        let table = try Table()
        await table.reach(.playerToMove)
        table.push(#"{"type":"opponentGone","gone":true,"claimWinInSeconds":8}"#)
        await eventually("weg") { table.session.online?.isOpponentGone == true }
        #expect(table.session.online?.canClaimWin == false)
        table.push(#"{"type":"opponentGone","gone":true,"claimWinInSeconds":0}"#)
        await eventually("Sieg möglich") { table.session.online?.canClaimWin == true }
        table.push(#"{"type":"opponentGone","gone":false}"#)
        await eventually("wieder da") { table.session.online?.isOpponentGone == false }
        #expect(table.session.online?.canClaimWin == false)
    }

    @Test func boardPlaysAlong() async throws {
        let board = SimulatedBoard()
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("Brett") { hub.state.isConnected && hub.placement != nil }
        let table = try Table(board: hub)
        await table.reach(.playerToMove)
        try await Task.sleep(for: .milliseconds(400))
        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually("Zug vom Brett") { table.server.requests.contains("POST /api/board/game/g1/move/e2e4") }
        table.push(FakeLichess.state("e2e4 e7e5"))
        await eventually("LEDs") { hub.litSquares == [Square("e7")!, Square("e5")!] }
    }

    /// Lichess hat den Zug schon. Zurückstellen am Brett ändert ihn nicht und fragt auch nicht ungewollt beim Gegner nach.
    @Test func puttingAMoveBackOnTheBoardIsAMismatch() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("Brett") { hub.state.isConnected && hub.placement != nil }
        let table = try Table(board: hub)
        await table.reach(.playerToMove)
        try await Task.sleep(for: .milliseconds(400))
        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually("Zug vom Brett") { table.session.game.uciMoves == ["e2e4"] && hub.status == .inSync }
        board.move(from: Square("e4")!, to: Square("e2")!)
        await eventually("Abweichung") { hub.status == .forbiddenMove(ChessMove(uci: "e4e2")!, squares: [Square("e2")!, Square("e4")!]) }
        #expect(table.session.game.uciMoves == ["e2e4"])
        #expect(!table.server.requests.contains { $0.contains("takeback") })
    }

    @Test func signedOutAndUnplayable() async throws {
        let table = try Table(greeting: nil)
        table.server.answer(stream, 401)
        table.session.online?.connect()
        await eventually("abgemeldet") { table.session.online?.problem == .signedOut }
    }

    @Test func unplayedGameStaysInTheList() throws {
        var record = GameRecord(online: OnlineGame(id: "g1", opponentName: "Anna"), playerSide: .black)
        #expect(record.isInterrupted && !record.isTwoPlayer && record.referenceElo == 1500)
        record.outcome = .win(.black, .resignation)
        let copy = try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(record))
        #expect(copy.online == record.online && copy.isFinished)
        #expect(try copy.pgn(playerName: "Ich").contains(#"[White "Anna"]"#))
    }
}

@MainActor private final class Hall {
    let server = FakeLichess()
    private(set) var started: [(game: OnlineGame, side: Side)] = []
    private(set) var lobby: OnlineLobby!

    init(invitationLifetime: Duration = .seconds(3600)) {
        lobby = OnlineLobby(client: server.client, userName: "Ich", retryDelay: .milliseconds(10), invitationLifetime: invitationLifetime) { [unowned self] in started.append(($0, $1)) }
        lobby.open()
    }

    func ready() async { await eventually("Ereignisse") { self.server.isOpen("/api/stream/event") } }
    func event(_ line: String) { server.push("/api/stream/event", line) }
}

@MainActor @Suite struct OnlineLobbyTests {
    private let control = TimeControl(minutes: 10, increment: 5)

    @Test func seekFindsAStranger() async throws {
        let hall = Hall()
        hall.server.setPlaying(FakeLichess.start("old", speed: "correspondence"))
        await hall.ready()
        hall.lobby.seek(control, isRated: true)
        await eventually("Suche") { hall.server.requests.contains("POST /api/board/seek time=10&increment=5&rated=true") }
        #expect(hall.lobby.wait == .stranger)
        hall.event(FakeLichess.event(start: "old"))
        hall.event(FakeLichess.event(start: "fern", speed: "correspondence"))
        hall.event(FakeLichess.event(start: "neu", color: "black", source: "lobby"))
        await eventually("Partie") { !hall.started.isEmpty }
        hall.server.close("/api/board/seek")
        try await Task.sleep(for: .milliseconds(40))
        #expect(hall.started.map(\.game.id) == ["neu"] && hall.started[0].side == .black && !hall.started[0].game.isFriend)
        #expect(hall.lobby.wait == nil && hall.server.count("POST /api/board/seek") == 1)
        hall.lobby.close()
    }

    /// Die Meldung ging verloren, die Partie steht aber in der Liste der laufenden.
    @Test func seekFindsTheGameWithoutTheEvent() async {
        let hall = Hall()
        await hall.ready()
        hall.lobby.seek(control, isRated: false)
        await eventually("Suche") { hall.server.isOpen("/api/board/seek") }
        hall.server.setPlaying(FakeLichess.start("neu", source: "lobby"))
        hall.server.close("/api/board/seek")
        await eventually("Partie") { hall.started.map(\.game.id) == ["neu"] }
        hall.lobby.close()
    }

    @Test func expiredSeekStartsAgainUntilCancelled() async throws {
        let hall = Hall()
        await hall.ready()
        hall.lobby.seek(control, isRated: false)
        await eventually("Suche") { hall.server.isOpen("/api/board/seek") }
        hall.server.close("/api/board/seek")
        await eventually("zweite Suche") { hall.server.count("POST /api/board/seek") == 2 }
        hall.lobby.cancel()
        hall.server.close("/api/board/seek")
        try await Task.sleep(for: .milliseconds(50))
        #expect(hall.server.count("POST /api/board/seek") == 2 && hall.lobby.wait == nil && hall.lobby.notice == nil)
        hall.lobby.close()
    }

    @Test func friendAccepts() async {
        let hall = Hall()
        await hall.ready()
        hall.server.greet("/api/challenge/Anna", #"{"id":"c1","url":"https://lichess.org/c1","status":"created"}"#)
        hall.lobby.challenge("Anna", control, isRated: false, side: .black)
        await eventually("gefragt") {
            hall.server.requests.contains("POST /api/challenge/Anna clock.limit=600&clock.increment=5&rated=false&color=black&keepAliveStream=true")
        }
        #expect(hall.lobby.wait == .friend("Anna"))
        hall.server.setPlaying(FakeLichess.start("c1", color: "black"))
        hall.server.push("/api/challenge/Anna", #"{"done":"accepted"}"#)
        hall.server.close("/api/challenge/Anna")
        await eventually("Partie") { hall.started.map(\.game.id) == ["c1"] }
        #expect(hall.started.first?.game.opponentName == "Anna" && hall.started.first?.game.isFriend == true)
        hall.lobby.close()
    }

    @Test func friendDeclines() async {
        let hall = Hall()
        await hall.ready()
        hall.server.greet("/api/challenge/Anna", #"{"id":"c1"}"#)
        hall.lobby.challenge("Anna", control, isRated: false, side: nil)
        await eventually("gefragt") { hall.server.isOpen("/api/challenge/Anna") }
        hall.server.push("/api/challenge/Anna", #"{"done":"declined"}"#)
        await eventually("abgelehnt") { hall.lobby.notice == .declined("Anna", reason: nil) }
        hall.event(#"{"type":"challengeDeclined","challenge":{"id":"c1","declineReason":"This is not the right time for me, please ask again later.","declineReasonKey":"later"}}"#)
        await eventually("mit Grund") { hall.lobby.notice == .declined("Anna", reason: "later") }
        #expect(hall.lobby.wait == nil)
        hall.lobby.close()
    }

    @Test func unknownNameAndCancel() async {
        let hall = Hall()
        await hall.ready()
        hall.server.answer("/api/challenge/Niemand", 404)
        hall.lobby.challenge("Niemand", control, isRated: false, side: nil)
        await eventually("unbekannt") { hall.lobby.notice == .refused("Niemand") }
        hall.server.greet("/api/challenge/Anna", #"{"id":"c1"}"#)
        hall.lobby.challenge("Anna", control, isRated: false, side: nil)
        #expect(hall.lobby.notice == nil)
        await eventually("Herausforderung steht") { hall.lobby.challengeID == "c1" }
        hall.lobby.cancel()
        await eventually("zurückgezogen") { hall.server.requests.contains("POST /api/challenge/c1/cancel") }
        hall.lobby.close()
    }

    private static let link = #"{"id":"c1","url":"https://lichess.org/game/c1"}"#

    @Test func invitationByLink() async throws {
        let hall = Hall()
        await hall.ready()
        hall.server.reply("/api/challenge/open", Self.link)
        hall.lobby.invite(control, isRated: false, side: .white)
        #expect(hall.lobby.wait == .invitation(nil))
        await eventually("Link") { hall.lobby.wait == .invitation(URL(string: "https://lichess.org/game/c1")) }
        #expect(hall.server.requests.contains("POST /api/challenge/c1/accept"))
        // Eine andere Partie, etwa am Computer begonnen, beendet das Warten nicht.
        hall.event(FakeLichess.event(start: "andere"))
        await eventually("läuft") { hall.lobby.running?.id == "andere" }
        #expect(hall.started.isEmpty)
        hall.event(FakeLichess.event(start: "c1"))
        await eventually("Partie") { hall.started.map(\.game.id) == ["c1"] }
        #expect(hall.lobby.wait == nil && hall.server.count("POST /api/challenge/c1/cancel") == 0)
        hall.lobby.close()
    }

    /// Beim Teilen verlässt man die App. Beginnt die Partie so lange, steht sie nach der Rückkehr im neuen Strom.
    @Test func invitationSurvivesTheBackground() async {
        let hall = Hall()
        await hall.ready()
        hall.server.reply("/api/challenge/open", Self.link)
        hall.lobby.invite(control, isRated: false, side: nil)
        await eventually("Link") { hall.lobby.challengeID == "c1" }
        hall.server.close("/api/stream/event", dropped: true)
        hall.server.greet("/api/stream/event", FakeLichess.event(start: "c1"))
        hall.lobby.open()
        await eventually("Partie") { hall.started.map(\.game.id) == ["c1"] }
        hall.lobby.close()
    }

    @Test func invitationIsWithdrawn() async {
        let hall = Hall()
        await hall.ready()
        hall.server.reply("/api/challenge/open", Self.link)
        hall.lobby.invite(control, isRated: false, side: nil)
        await eventually("Link") { hall.lobby.challengeID == "c1" }
        hall.lobby.close()
        await eventually("zurückgezogen") { hall.server.count("POST /api/challenge/c1/cancel") == 1 }
        #expect(hall.lobby.wait == nil && hall.lobby.notice == nil)
    }

    @Test func invitationExpires() async {
        let hall = Hall(invitationLifetime: .milliseconds(20))
        await hall.ready()
        hall.server.reply("/api/challenge/open", Self.link)
        hall.lobby.invite(control, isRated: false, side: nil)
        await eventually("abgelaufen") { hall.lobby.notice == .expired }
        hall.server.answer("/api/challenge/open", 429)
        hall.lobby.invite(control, isRated: false, side: nil)
        await eventually("Pause") { hall.lobby.notice == .rateLimited }
        hall.lobby.close()
    }

    @Test func incomingChallenge() async throws {
        let hall = Hall()
        await hall.ready()
        hall.event(FakeLichess.challenge("c1"))
        hall.event(FakeLichess.challenge("c2", from: "Bernd"))
        hall.event(FakeLichess.challenge("c3", variant: "chess960"))
        hall.event(FakeLichess.challenge("c4", speed: "correspondence"))
        hall.event(FakeLichess.challenge("c5", from: "Ich"))
        hall.event(#"{"type":"challengeCanceled","challenge":{"id":"c2"}}"#)
        hall.event(#"{"type":"etwas Neues"}"#)
        await eventually("eine bleibt") { hall.lobby.challenges.map(\.id) == ["c1"] }
        let challenge = try #require(hall.lobby.challenges.first)
        #expect(challenge.clockLimit == 600 && challenge.clockIncrement == 5)
        hall.lobby.accept(challenge)
        await eventually("angenommen") { hall.server.requests.contains("POST /api/challenge/c1/accept") }
        hall.event(FakeLichess.event(start: "c1"))
        await eventually("Partie") { hall.started.map(\.game.id) == ["c1"] }
        hall.lobby.close()
    }

    @Test func runningGameIsOffered() async {
        let hall = Hall()
        await hall.ready()
        hall.event(FakeLichess.event(start: "g1"))
        await eventually("läuft") { hall.lobby.running?.id == "g1" }
        #expect(hall.started.isEmpty)
        hall.lobby.joinRunning()
        #expect(hall.started.map(\.game.id) == ["g1"])
        // Meldet Lichess den Beginn noch einmal, gilt er nur bis zum Ende der Partie.
        hall.event(FakeLichess.event(start: "g1"))
        await eventually("läuft noch") { hall.lobby.running?.id == "g1" }
        hall.event(#"{"type":"gameFinish","game":{"gameId":"g1"}}"#)
        await eventually("vorbei") { hall.lobby.running == nil }
        hall.lobby.close()
    }

    @Test func offlineAndSignedOut() async {
        let hall = Hall()
        await hall.ready()
        hall.server.setOffline(true)
        hall.lobby.seek(control, isRated: false)
        await eventually("offline") { hall.lobby.notice == .offline }
        hall.server.setOffline(false)
        hall.server.answer("/api/account/playing", 401)
        hall.lobby.seek(control, isRated: false)
        await eventually("abgemeldet") { hall.lobby.notice == .signedOut }
        hall.lobby.close()
    }

    /// Eine Anmeldung ohne die Erlaubnis zum Spielen lehnt Lichess mit 403 ab. Weiter zu versuchen hilft da nicht.
    @Test func missingPermissionAsksForANewSignIn() async {
        let hall = Hall()
        await hall.ready()
        var signOuts = 0
        hall.lobby.onSignedOut = { signOuts += 1 }
        hall.server.answer("/api/stream/event", 403, 403)
        hall.lobby.open()
        await eventually("gefragt") { hall.server.count("GET /api/stream/event") == 2 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(hall.lobby.notice == nil && signOuts == 0, "erst, wenn jemand spielen will")
        hall.lobby.enter()
        await eventually("Erlaubnis fehlt") { hall.lobby.notice == .signedOut }
        #expect(signOuts == 1)
        hall.lobby.close()
    }

    /// Jede Einladung wird einmal gemeldet, auch wenn Lichess sie nach einem Abbruch noch einmal schickt.
    @Test func invitationsAreNews() async throws {
        let hall = Hall()
        await hall.ready()
        hall.event(FakeLichess.challenge("c1"))
        hall.event(FakeLichess.challenge("c2", from: "Bernd"))
        await eventually("beide da") { hall.lobby.challenges.count == 2 }
        #expect(hall.lobby.news?.id == "c1" && hall.lobby.waiting == nil)
        hall.lobby.markAnnounced(try #require(hall.lobby.news))
        #expect(hall.lobby.news?.id == "c2" && hall.lobby.waiting?.id == "c1")

        hall.server.greet("/api/stream/event", FakeLichess.challenge("c1"))
        hall.server.close("/api/stream/event", dropped: true)
        await eventually("wieder da") { hall.lobby.challenges.map(\.id) == ["c1"] }
        #expect(hall.lobby.news == nil && hall.lobby.waiting?.id == "c1")
        hall.event(#"{"type":"challengeCanceled","challenge":{"id":"c1"}}"#)
        await eventually("zurückgezogen") { hall.lobby.waiting == nil }

        hall.lobby.enter()
        hall.event(FakeLichess.challenge("c3"))
        await eventually("steht dort") { hall.lobby.challenges.map(\.id) == ["c3"] }
        #expect(hall.lobby.news == nil, "Der Bildschirm zeigt sie selbst")
        hall.lobby.leave()
        hall.event(FakeLichess.challenge("c4"))
        await eventually("hört weiter zu") { hall.lobby.news?.id == "c4" }
        // Am Computer angenommen.
        hall.event(FakeLichess.event(start: "c4"))
        await eventually("erledigt") { hall.lobby.news == nil && hall.lobby.running?.id == "c4" }
        hall.lobby.close()
    }

    @Test func backgroundStopsListening() async {
        let hall = Hall()
        await hall.ready()
        hall.lobby.setInBackground(true)
        hall.event(FakeLichess.challenge("c1"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(hall.lobby.challenges.isEmpty)
        hall.server.greet("/api/stream/event", FakeLichess.challenge("c1"))
        hall.lobby.setInBackground(false)
        await eventually("nachgeholt") { hall.lobby.news?.id == "c1" }
        hall.lobby.close()
    }

    /// Lichess meldet eine angebotene Revanche als Herausforderung, von einem Gast ohne Namen.
    @Test func rematchOfferIsTaken() async {
        let hall = Hall()
        await hall.ready()
        let game = OnlineGame(id: "g1", opponentName: "Anna", opponentRating: 1520, isFriend: true)
        hall.event(FakeLichess.challenge("n1", rematchOf: "g1"))
        await eventually("Angebot") { hall.lobby.news?.rematchOf == "g1" }
        hall.lobby.rematch(of: game, control, side: .black)
        await eventually("angenommen") { hall.server.requests.contains("POST /api/challenge/n1/accept") }
        hall.event(FakeLichess.event(start: "n1"))
        await eventually("Partie") { hall.started.map(\.game.id) == ["n1"] }
        hall.lobby.rematch(of: game, control, side: .black)
        await eventually("ohne Angebot eine neue") { hall.server.count("POST /api/challenge/Anna") == 1 }
        hall.lobby.close()

        let guest = Hall()
        await guest.ready()
        guest.event(#"{"type":"challenge","challenge":{"id":"n2","challenger":null,"variant":{"key":"standard"},"rated":false,"speed":"rapid","timeControl":{"type":"clock","limit":600,"increment":5},"color":"white","rematchOf":"g2"}}"#)
        await eventually("Gast") { guest.lobby.news?.id == "n2" }
        guest.lobby.close()
    }

    @Test func namesAndTimes() {
        #expect(OnlineLobby.isName("Anna_b-9"))
        #expect(!OnlineLobby.isName("a") && !OnlineLobby.isName("Jörg") && !OnlineLobby.isName("a/b"))
        #expect(TimeControl.presets.filter { $0.isAllowedOnline(withStranger: true) }.map(\.minutes) == [10, 10, 15, 30, 60])
        #expect(TimeControl.presets.allSatisfy { $0.isAllowedOnline(withStranger: false) })
    }
}
