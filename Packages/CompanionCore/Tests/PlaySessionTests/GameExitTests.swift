import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct NoOpponent: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { throw EngineError.noLegalMove }
}

/// Bewertet jede Stellung gleich, aus Sicht der Seite am Zug. `nil`: Die Engine antwortet nicht.
private struct FixedAnalyzer: PositionAnalyzer {
    var score: Int?

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        guard let score else { throw EngineError.failed("kaputt") }
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(score), pv: ["a2a3"], depth: 12)])
    }
}

/// Zehn Züge je Seite, danach ist Weiß dran.
private let tenMoves = ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5", "d2d3", "g8f6", "b1c3", "d7d6",
                        "h2h3", "h7h6", "a2a3", "a7a6", "e1g1", "e8g8", "f1e1", "f8e8", "c1e3", "c8e6"]

@MainActor private func session(_ moves: [String], score: Int? = 0, opponent: OpponentConfig? = .maia(.small, elo: 1500), hasEngine: Bool = true) throws -> GameSession {
    let record = GameRecord(opponent: opponent, playerSide: .white, moves: moves.map { ChessMove(uci: $0)! })
    let session = try GameSession(record: record, opponent: NoOpponent(), analyzer: hasEngine ? FixedAnalyzer(score: score) : nil)
    session.start()
    return session
}

extension GameSession {
    fileprivate func exit(_ kind: GameExit.Kind) -> GameExit? { exits.first { $0.kind == kind } }
}

@MainActor @Suite struct GameExitTests {
    /// Zuerst der Weg, bei dem nichts verloren geht, zuletzt der, der die Partie kostet.
    @Test func pausingComesFirst() throws {
        let session = try session(tenMoves)
        #expect(session.exits.map(\.kind) == [.later, .draw, .resign])
        #expect(session.exits.map(\.title) == ["Später weiterspielen", "Remis anbieten", "Aufgeben"])
        #expect(session.exit(.later)?.detail == "Die Partie bleibt gespeichert")
        #expect(session.exits.map(\.isEnabled) == [true, true, true])
    }

    /// Ohne einen Zug gibt es nichts zu sichern, nach dem Ende nichts mehr zu entscheiden.
    @Test func nothingToDecideBeforeAndAfter() throws {
        #expect(try session([]).exits.isEmpty)
        let session = try session(["e2e4", "e7e5"])
        session.resign()
        #expect(session.exits.isEmpty)
    }

    @Test func twoPlayersAgreeOnADraw() throws {
        let session = try session(["e2e4"], opponent: nil)
        #expect(session.exits.map(\.title) == ["Später weiterspielen", "Remis vereinbaren", "Aufgeben"])
        #expect(session.exits.map(\.isEnabled) == [true, true, true])
    }

    // MARK: - Remis gegen den Computer

    @Test(arguments: [300, 0, -50]) func computerTakesADrawUnlessItIsBetter(score: Int) async throws {
        let session = try session(tenMoves, score: score)
        #expect(await session.offerDraw() == .accepted)
        #expect(session.phase == .over(.draw(.agreement)))
        #expect(session.record.outcome == .draw(.agreement))
        #expect(session.record.resultText == "Der Computer hat dein Remis nach zehn Zügen angenommen")
    }

    @Test func computerPlaysOnWhenItIsBetter() async throws {
        let session = try session(tenMoves, score: -120)
        #expect(await session.offerDraw() == .declined)
        #expect(!session.isEnded && session.phase == .playerToMove)
        // In derselben Stellung bliebe es dabei.
        #expect(session.exit(.draw)?.isEnabled == false)
        #expect(session.exit(.draw)?.detail == "Wieder möglich nach deinem nächsten Zug")
        #expect(await session.offerDraw() == nil)
        session.play(ChessMove(uci: "d3d4")!)
        #expect(session.exit(.draw)?.detail == "Sobald du am Zug bist")
    }

    /// Sonst wäre jede Partie nach dem ersten Zug remis zu haben.
    @Test func noDrawInTheOpening() async throws {
        let session = try session(Array(tenMoves.dropLast(2)))
        #expect(session.exit(.draw)?.isEnabled == false)
        #expect(session.exit(.draw)?.detail == "Frühestens nach zehn Zügen")
        #expect(await session.offerDraw() == nil)
        #expect(!session.isEnded)
    }

    @Test func withoutAnAnswerTheGameGoesOn() async throws {
        let session = try session(tenMoves, score: nil)
        #expect(await session.offerDraw() == .unanswered)
        #expect(!session.isEnded && session.exit(.draw)?.isEnabled == true)
    }

    @Test func noOfferWithoutAnEngine() throws {
        #expect(try session(tenMoves, hasEngine: false).exits.map(\.kind) == [.later, .resign])
    }

    /// Wer schon weitergezogen oder die Partie verlassen hat, will kein Remis mehr.
    @Test(arguments: [true, false]) func theOfferEndsWithTheNextMoveOrOnLeaving(moves: Bool) async throws {
        let session = try session(tenMoves)
        let answer = Task { await session.offerDraw(pause: .milliseconds(100)) }
        await eventually("Angebot") { session.isDrawOffered }
        #expect(session.exit(.draw)?.isEnabled == false)
        if moves { session.play(ChessMove(uci: "d3d4")!) } else { session.pause() }
        #expect(await answer.value == nil)
        #expect(!session.isEnded && !session.isDrawOffered)
    }
}
