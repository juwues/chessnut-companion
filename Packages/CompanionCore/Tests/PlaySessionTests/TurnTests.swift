import Analysis
import ChessDomain
import Coach
@testable import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Antwortet mit irgendeinem legalen Zug und merkt sich, für wen er ziehen sollte.
private actor WatchedOpponent: MoveProvider {
    private(set) var asked: [Side] = []
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        let game = try position.game()
        asked.append(game.sideToMove)
        try? await Task.sleep(for: .milliseconds(Int.random(in: 0...3)))
        guard let move = game.legalMoves.randomElement() else { throw EngineError.noLegalMove }
        return move
    }
}

/// Hält jeden Zug für schwach, damit sich der Live-Coach so oft wie möglich meldet.
private struct HarshAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let game = try position.game()
        try? await Task.sleep(for: .milliseconds(Int.random(in: 0...3)))
        guard let best = game.legalMoves.first else { throw EngineError.noLegalMove }
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(600), pv: [best.uci], depth: 12)])
    }
}

@MainActor @Suite struct TurnTests {
    private func session(_ opponent: WatchedOpponent, patience: Duration, entrance: Duration = .zero, side: Side = .white) throws -> GameSession {
        let session = try GameSession(record: GameRecord(opponent: .maia(.small, elo: 1500), playerSide: side), opponent: opponent,
                                      analyzer: HarshAnalyzer(), isLiveCoachOn: { _, _ in true }, nudgePatience: patience, missedPatience: .milliseconds(30))
        session.start(after: entrance)
        return session
    }

    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    /// Meldung schließen, Gegner zieht, zurücknehmen: Die Frist der Meldung darf danach nichts mehr auslösen.
    @Test func closedTalkLeavesNothingBehind() async throws {
        let opponent = WatchedOpponent(), session = try session(opponent, patience: .milliseconds(200))
        session.play(ChessMove(uci: "g2g4")!)
        await eventually("Meldung") { session.phase == .coachInterrupts }
        session.closeTalk()
        await eventually("Antwort") { session.phase == .playerToMove }
        session.takeBack()
        #expect(session.game.moves.isEmpty)
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.game.moves.isEmpty)
        #expect(session.phase == .playerToMove)
        #expect(await opponent.asked == [.black])
    }

    /// Auch wer nach dem Schließen nur überlegt, behält seinen Zug.
    @Test func closedTalkLeavesTimeToThink() async throws {
        let opponent = WatchedOpponent(), session = try session(opponent, patience: .milliseconds(200))
        session.play(ChessMove(uci: "g2g4")!)
        await eventually("Meldung") { session.phase == .coachInterrupts }
        session.closeTalk()
        await eventually("Antwort") { session.phase == .playerToMove }
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.game.moves.count == 2)
        #expect(session.phase == .playerToMove)
    }

    enum Action: CaseIterable { case play, takeBack, close, open, hint, background, foreground, skipEnding, wait }

    /// Was auch immer der Spieler wann antippt: Für ihn zieht nie jemand anderes.
    @Test(arguments: 0..<24) func nobodyElseMovesForThePlayer(_ run: Int) async throws {
        // Mit Schwarz beginnt der Computer, und manchmal kommt der Bildschirm gerade erst.
        let side: Side = run % 4 < 2 ? .white : .black
        let opponent = WatchedOpponent(), session = try session(opponent, patience: .milliseconds(run % 3 * 4 + 2), entrance: .milliseconds(run % 2 * 20), side: side)
        var log: [String] = []
        for _ in 0..<120 where !session.isEnded {
            let action = Action.allCases.randomElement()!
            log.append("\(action)@\(session.phase)")
            switch action {
            case .play: if session.phase == .playerToMove, let move = session.game.legalMoves.randomElement() { session.play(move) }
            case .takeBack: session.takeBack()
            case .close: session.closeTalk()
            case .open: session.openTalk()
            case .hint: session.requestHint()
            case .background: session.setInBackground(true)
            case .foreground: session.setInBackground(false)
            case .skipEnding: session.skipEnding()
            case .wait: break
            }
            try? await Task.sleep(for: .milliseconds(Int.random(in: 0...6)))
            guard await !opponent.asked.contains(side) else {
                Issue.record("Für den Spieler gezogen nach: \(log.suffix(12).joined(separator: ", "))")
                break
            }
        }
        session.pause()
    }
}
