import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private let maia = OpponentConfig.maia(.small, elo: 1500)
private let stockfish = OpponentConfig.stockfish(elo: 1800)

/// Spielt den ersten passenden Zug und merkt sich, wer gefragt wurde.
private actor Computer: MoveProvider {
    private(set) var asked: [OpponentConfig] = []
    private let reply: String
    init(_ reply: String) { self.reply = reply }

    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        asked.append(opponent)
        return ChessMove(uci: reply)!
    }
}

/// Antwortet nie.
private struct SleepyComputer: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        try await Task.sleep(for: .seconds(60))
        throw EngineError.noLegalMove
    }
}

/// Jeder Zug der Dame nach g4 oder g5 verliert sie, alles andere ist ausgeglichen.
private struct QueenAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let lines = switch position.moves {
        case ["e2e4", "d7d5"]: [EngineLine(score: .centipawns(60), pv: ["e4d5"], depth: 10)]
        case ["e2e4", "d7d5", "d1g4"]: [EngineLine(score: .centipawns(900), pv: ["c8g4", "f2f3"], depth: 10)]
        default: [EngineLine(score: .centipawns(0), pv: [], depth: 10)]
        }
        return PositionEvaluation(lines: lines)
    }
}

@MainActor private func eventually(_ what: String = "", _ condition: () async -> Bool) async {
    for _ in 0..<400 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Zeit abgelaufen: \(what)")
}

@MainActor private func session(_ computer: any MoveProvider = SleepyComputer(), opponent: OpponentConfig? = nil, side: Side = .white,
                                moves: [String] = [], analyzer: (any PositionAnalyzer)? = nil, coached: @escaping @autoclosure @MainActor () -> CoachAudience = .nobody, limit: Int? = nil,
                                board: BoardHub? = nil,
                                onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws -> GameSession {
    let record = GameRecord(opponent: opponent, playerSide: side, moves: moves.map { ChessMove(uci: $0)! }, helpLimit: limit)
    let session = try GameSession(record: record, opponent: computer, analyzer: analyzer, isLiveCoachOn: { coached().includes($1, ownSide: $0.playerSide) }, board: board,
                                  thinkTime: .none, nudgePatience: .seconds(60), onChange: { onChange($0.record) })
    session.start()
    return session
}

@MainActor private func play(_ session: GameSession, _ moves: String...) {
    for move in moves { #expect(session.play(ChessMove(uci: move)!), "\(move)") }
}

@MainActor @Suite struct TwoPlayerTests {
    @Test func bothSidesPlayAndEverythingIsRecorded() throws {
        var saved: GameRecord?
        let session = try session { saved = $0 }
        play(session, "f2f3", "e7e5", "g2g4")
        #expect(session.phase == .playerToMove)
        play(session, "d8h4")
        #expect(session.phase == .over(.win(.black, .checkmate)))
        #expect(saved?.moves.count == 4)
        #expect(saved?.isFinished == true && saved?.isTwoPlayer == true)
    }

    @Test func takeBackIsOnePly() throws {
        let session = try session(moves: ["e2e4", "e7e5", "g1f3"])
        session.takeBack()
        #expect(session.game.uciMoves == ["e2e4", "e7e5"])
        session.takeBack()
        session.takeBack()
        #expect(!session.canTakeBack)
    }

    @Test func eitherSideMayResignOrBothAgree() throws {
        let first = try session(moves: ["e2e4"]), second = try session(moves: ["e2e4"])
        first.resign(.black)
        #expect(first.game.outcome == .win(.white, .resignation))
        second.agreeDraw()
        #expect(second.record.outcome == .draw(.agreement))
        let third = try session(opponent: maia)
        third.agreeDraw()
        third.resign(.black)
        #expect(!third.game.isOver)
    }

    @Test func names() throws {
        #expect(try session().name(of: .black) == "Schwarz")
        let single = try session(opponent: maia, side: .black)
        #expect(single.name(of: .black) == "Du" && single.name(of: .white) == "Gegner")
    }

    /// Beide ziehen am Brett, der zweite so schnell, dass es dazwischen nicht zur Ruhe kommt.
    @Test func bothSidesPlayOnTheBoard() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let session = try session(board: hub)
        await eventually("Stellung erkannt") { hub.synchronizer.hasMatched }
        board.move(from: Square("e2")!, to: Square("e4")!)
        board.move(from: Square("e7")!, to: Square("e5")!)
        await eventually("beide Züge") { session.game.uciMoves == ["e2e4", "e7e5"] }
        #expect(hub.status == .inSync && hub.litSquares.isEmpty)
        board.move(from: Square("g1")!, to: Square("f3")!)
        await eventually("dritter Zug") { session.game.uciMoves.count == 3 }
        session.pause()
    }

    /// Zu zweit und gegen den Computer, solange er überlegt.
    @Test(arguments: [OpponentConfig?.none, .some(maia)])
    func puttingAMoveBackOnTheBoardTakesItBack(opponent: OpponentConfig?) async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let session = try session(opponent: opponent, board: hub)
        board.move(from: Square("b1")!, to: Square("a3")!)
        await eventually("Zug") { session.game.uciMoves == ["b1a3"] && hub.status == .inSync }
        #expect(session.phase == (opponent == nil ? .playerToMove : .opponentThinking))
        board.move(from: Square("a3")!, to: Square("b1")!)
        await eventually("zurückgenommen") { session.game.moves.isEmpty }
        #expect(session.phase == .playerToMove && session.record.moves.isEmpty)
        #expect(hub.status == .inSync && hub.litSquares.isEmpty)
        board.move(from: Square("b1")!, to: Square("c3")!)
        await eventually("anderer Zug") { session.game.uciMoves == ["b1c3"] }
        session.pause()
    }

    // MARK: - Coach

    @Test func hintAddressesWhoeverIsToMove() async throws {
        let session = try session(moves: ["e2e4"], analyzer: QueenAnalyzer())
        session.requestHint()
        await eventually { session.talk?.messages.count == 1 }
        #expect(session.talk?.side == .black)
    }

    @Test func liveCoachCommentsWithoutHoldingAnyoneUp() async throws {
        let session = try session(moves: ["e2e4", "d7d5"], analyzer: QueenAnalyzer(), coached: .both)
        play(session, "d1g4")
        await eventually { session.talk != nil }
        #expect(session.phase == .playerToMove)
        #expect(session.talk?.side == .white && session.talk?.isOpen == false)
        session.openTalk()
        await eventually("Ursache") { session.talk?.questions.first?.kind == .better }
        session.ask(.better)
        #expect(session.coachBoard?.placement[Square("d1")!] == Piece(.white, .queen))
        play(session, "c8g4")
        #expect(session.talk == nil)
    }

    /// Ein Kind bekommt Hilfe, der Erwachsene nicht.
    @Test func liveCoachHelpsOnlyOne() async throws {
        let blunder = ["e2e4", "d7d5"]
        let own = try session(moves: blunder, analyzer: QueenAnalyzer(), coached: .own)
        play(own, "d1g4")
        await eventually { own.talk != nil }
        #expect(own.talk?.side == .white)
        // Dieselbe Farbe, aber hier sitzt der andere.
        for (side, audience) in [(Side.white, CoachAudience.partner), (.black, .own)] {
            let other = try session(side: side, moves: blunder, analyzer: QueenAnalyzer(), coached: audience)
            play(other, "d1g4")
            try await Task.sleep(for: .milliseconds(80))
            #expect(other.talk == nil)
        }
    }

    /// Zu zweit hat jeder seine eigenen Tipps, gezählt wird nach dem, der am Zug ist.
    @Test func hintsRunOutForEachSide() async throws {
        let session = try session(analyzer: QueenAnalyzer(), limit: 1)
        #expect(session.hintsLeft == 1)
        session.requestHint()
        await eventually { session.talk?.messages.isEmpty == false }
        #expect(session.hintsLeft == 0)
        play(session, "e2e4")
        #expect(session.hintsLeft == 1 && session.canRequestHint)
        play(session, "e7e5")
        #expect(session.hintsLeft == 0 && !session.canRequestHint)
        // Übernimmt der Computer eine Seite, gilt für den anderen weiter, was vereinbart war.
        session.letComputerTakeOver(.black, as: stockfish)
        #expect(session.hintsLeft == 0 && !session.canRequestHint)
        #expect(GameRecord(repeating: session.record).helpLimit == 1)
    }

    /// Zu zweit liest der andere mit, da sagt das Schließen nichts über den Live-Coach gegen den Computer.
    @Test func closingUnreadDoesNotCountForTwo() async throws {
        let record = GameRecord(opponent: nil, playerSide: .white, moves: ["e2e4", "d7d5"].map { ChessMove(uci: $0)! })
        let session = try GameSession(record: record, opponent: SleepyComputer(), analyzer: QueenAnalyzer(), isLiveCoachOn: { _, _ in true },
                                      onNudge: { _ in Issue.record("zählt nicht"); return true }, nudgePatience: .seconds(60))
        session.start()
        session.play(ChessMove(uci: "d1g4")!)
        await eventually("Meldung") { session.talk?.kind == .mistake }
        session.dismissTalk()
        #expect(session.talk == nil && !session.offersSilence)
    }

    @Test func coachMessagesRunOutForEachSide() async throws {
        let session = try session(moves: ["e2e4", "d7d5"], analyzer: QueenAnalyzer(), coached: .both, limit: 1)
        play(session, "d1g4")
        await eventually { session.talk != nil }
        #expect(session.messagesLeft(for: .white) == 0 && session.messagesLeft(for: .black) == 1 && session.hintsLeft == 1)
    }

    /// Wer ihn nur für den anderen anlässt, schließt die eigene Meldung, auch eine, nach der noch gesucht wird.
    @Test func liveCoachFollowsTheSettingDuringTheGame() async throws {
        var audience = CoachAudience.both
        let shown = try session(moves: ["e2e4", "d7d5"], analyzer: QueenAnalyzer(), coached: audience)
        play(shown, "d1g4")
        await eventually { shown.talk != nil }
        audience = .own
        shown.liveCoachChanged()
        #expect(shown.talk?.side == .white)
        audience = .partner
        shown.liveCoachChanged()
        #expect(shown.talk == nil)

        audience = .both
        let searching = try session(moves: ["e2e4", "d7d5"], analyzer: QueenAnalyzer(), coached: audience)
        play(searching, "d1g4")
        audience = .partner
        searching.liveCoachChanged()
        try await Task.sleep(for: .milliseconds(80))
        #expect(searching.talk == nil)
    }

    @Test func liveCoachCanBeOff() async throws {
        let session = try session(moves: ["e2e4", "d7d5"], analyzer: QueenAnalyzer())
        play(session, "d1g4")
        try await Task.sleep(for: .milliseconds(80))
        #expect(session.talk == nil)
    }
}

@MainActor @Suite struct HandoverTests {
    @Test func humanTakesOverWhileTheComputerThinks() async throws {
        var saved: GameRecord?
        let session = try session(opponent: maia) { saved = $0 }
        play(session, "e2e4")
        #expect(session.phase == .opponentThinking)
        session.letHumanTakeOver()
        #expect(session.phase == .playerToMove)
        #expect(session.isTwoPlayer && saved?.isTwoPlayer == true)
        play(session, "e7e5", "g1f3")
        #expect(session.record.handovers == [Handover(ply: 1, side: .black, previous: maia, playerSide: .white)])
        // Die Stärke des früheren Gegners bleibt der beste Richtwert.
        #expect(session.record.referenceElo == 1500)
    }

    @Test func humanTakesOverWhenTheComputerFails() async throws {
        let session = try session(Computer("a1a1"), opponent: maia)
        play(session, "e2e4")
        await eventually { if case .opponentFailed = session.phase { true } else { false } }
        session.letHumanTakeOver()
        play(session, "e7e5")
    }

    @Test func computerTakesOverTheSideToMove() async throws {
        let computer = Computer("e7e5")
        let session = try session(computer, moves: ["e2e4"])
        session.letComputerTakeOver(.black, as: stockfish)
        #expect(session.phase == .opponentThinking)
        await eventually { session.game.uciMoves == ["e2e4", "e7e5"] }
        #expect(session.phase == .playerToMove)
        #expect(await computer.asked == [stockfish])
        #expect(session.name(of: .white) == "Du")
    }

    /// Geht der Besitzer des Telefons, erzählt die App aus Sicht dessen, der bleibt.
    @Test func computerTakesOverTheOwnersSide() async throws {
        let session = try session(moves: ["e2e4"])
        session.letComputerTakeOver(.white, as: stockfish)
        #expect(session.phase == .playerToMove)
        #expect(session.playerSide == .black && session.record.isHuman(.black) && !session.record.isHuman(.white))
        play(session, "e7e5")
        #expect(session.phase == .opponentThinking)
        let pgn = try session.record.pgn(playerName: "Ich")
        #expect(pgn.contains("[White \"Ich, Stockfish 1800\"]"))
        #expect(pgn.contains("[Black \"Mitspieler\"]"))
    }

    @Test func thereAndBackWithoutAMoveLeavesNoTrace() throws {
        let running = try session(opponent: maia, moves: ["e2e4", "e7e5"]), fresh = try session(opponent: maia)
        running.letHumanTakeOver()
        running.letComputerTakeOver(.black, as: maia)
        #expect(running.record.handovers == nil)
        fresh.letHumanTakeOver()
        #expect(fresh.record.handovers == nil && fresh.record.isTwoPlayer)
    }

    @Test func takingBackPastAHandoverKeepsWhoIsPlaying() throws {
        let session = try session(opponent: maia, moves: ["e2e4", "e7e5"])
        session.letHumanTakeOver()
        play(session, "g1f3")
        for _ in 0..<2 { session.takeBack() }
        #expect(session.isTwoPlayer)
        #expect(session.record.handovers?.map(\.ply) == [1])
        session.takeBack()
        #expect(session.record.handovers == nil)
    }

    @Test func notAfterTheEndOrForTheWrongKindOfGame() throws {
        let over = try session(opponent: maia, moves: ["e2e4", "e7e5"])
        over.letComputerTakeOver(.white, as: stockfish)
        #expect(over.playerSide == .white && !over.isTwoPlayer)
        over.resign()
        over.letHumanTakeOver()
        #expect(!over.isTwoPlayer)
    }

    /// Der Mensch hat den Zug am Brett schon ausgeführt, bevor er in der App übernimmt.
    @Test func moveAlreadyOnTheBoardCountsAfterTheHandover() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        let session = try session(opponent: maia, board: hub)
        try await Task.sleep(for: .milliseconds(400))
        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually("Zug") { session.phase == .opponentThinking }
        board.move(from: Square("e7")!, to: Square("e5")!)
        try await Task.sleep(for: .milliseconds(500))
        #expect(session.game.moves.count == 1)
        session.letHumanTakeOver()
        await eventually("nachgeholt") { session.game.uciMoves == ["e2e4", "e7e5"] }
        session.pause()
    }

    @Test func survivesSavingAndReadsOlderGames() throws {
        let session = try session(opponent: maia, moves: ["e2e4", "e7e5"])
        session.letHumanTakeOver()
        play(session, "g1f3")
        let data = try JSONEncoder().encode(session.record)
        #expect(try JSONDecoder().decode(GameRecord.self, from: data) == session.record)
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","startedAt":0,"opponent":{"maia":{"_0":"5m","elo":1100}},"playerSide":"black","startFEN":"\#(ChessGame.standardFEN)","moves":["e2e4"]}"#
        let record = try JSONDecoder().decode(GameRecord.self, from: Data(old.utf8))
        #expect(record.opponent == .maia(.small, elo: 1100) && !record.isTwoPlayer && record.handovers == nil)
    }
}
