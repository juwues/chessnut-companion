import Analysis
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Rechnet erst, wenn der Test es erlaubt.
private actor GatedAnalyzer: PositionAnalyzer {
    private var isOpen: Bool
    private let fails: Bool
    init(isOpen: Bool = true, fails: Bool = false) { self.isOpen = isOpen; self.fails = fails }

    func release() { isOpen = true }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        if fails { throw EngineError.noLegalMove }
        while !isOpen { try await Task.sleep(for: .milliseconds(2)) }
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: [], depth: 1)])
    }
}

@MainActor @Suite struct ReviewDeskTests {
    private let library = GameLibrary(archive: GameArchive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
                                      recordings: RecordingArchive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))

    private func game(day: Int, opponent: OpponentConfig? = nil, moves: [String] = ["f2f3", "e7e5", "g2g4", "d8h4"],
                      outcome: GameOutcome? = .win(.black, .checkmate)) -> GameRecord {
        GameRecord(startedAt: Date(timeIntervalSince1970: Double(day) * 86400), opponent: opponent, playerSide: .white,
                   moves: moves.compactMap(ChessMove.init(uci:)), outcome: outcome)
    }

    private func desk(_ analyzer: some PositionAnalyzer, unreadable: Set<UUID> = []) -> ReviewDesk {
        ReviewDesk { [library] record in
            unreadable.contains(record.id) ? nil : try? ReviewSession(record: record, reviewer: GameReviewer(analyzer: analyzer, predictor: nil), coach: nil) { library.apply($0) }
        }
    }

    /// Auch zu zweit und nach wenigen Zügen: Jede beendete Partie soll sofort aufgehen.
    @Test func everyFinishedGameAwaitsReview() {
        let two = game(day: 1), short = game(day: 2, opponent: .maia(.small, elo: 1200), moves: ["e2e4"], outcome: .win(.black, .resignation))
        [two, short, game(day: 3, outcome: nil), game(day: 4, moves: [], outcome: .win(.black, .resignation))].forEach(library.add)
        #expect(library.records.awaitingReview.map(\.id) == [short.id, two.id])
        library.update(short.id) { $0.review = GameReview(moves: [], accuracyWhite: 80, accuracyBlack: 80) }
        #expect(library.records.awaitingReview.map(\.id) == [two.id])
    }

    @Test func gamesAreReadyBeforeTheyAreOpened() async throws {
        let games = [game(day: 1), game(day: 2)]
        games.forEach(library.add)
        let desk = desk(GatedAnalyzer())
        library.onChange = { [library] _ in desk.workAhead(on: library.records.awaitingReview) }
        desk.workAhead(on: library.records.awaitingReview)
        #expect(desk.ahead?.record.id == games[1].id, "Die neueste zuerst")
        await eventually("alle ausgewertet") { library.records.awaitingReview.isEmpty }
        for game in games {
            let saved = try #require(library[game.id])
            let session = try #require(desk.open(saved))
            #expect(session.state == .done && session.verdict != nil, "Ohne Warten")
        }
    }

    @Test func openingTakesOverTheRunningReview() async throws {
        let record = game(day: 1), analyzer = GatedAnalyzer(isOpen: false), desk = desk(analyzer)
        library.add(record)
        desk.workAhead(on: [record])
        let running = desk.ahead
        #expect(desk.open(record) === running && desk.ahead == nil)
        #expect(desk.open(record) === running)
        // Nach dem Ende einer fortgesetzten Partie liegt sie schon offen da, dann rechnet keine zweite daran.
        desk.workAhead(on: [record])
        #expect(desk.ahead == nil)
        await analyzer.release()
        await eventually("ausgewertet") { running?.state == .done }
    }

    @Test func openedGameGetsAllTheTime() throws {
        let first = game(day: 1), second = game(day: 2), desk = desk(GatedAnalyzer(isOpen: false))
        desk.workAhead(on: [first])
        #expect(desk.open(second) != nil && desk.ahead == nil)
        desk.close()
        #expect(desk.opened == nil)
        desk.workAhead(on: [first])
        desk.forget(second.id)
        #expect(desk.ahead != nil)
        desk.forget(first.id)
        #expect(desk.ahead == nil)
    }

    @Test func brokenGamesDoNotBlockTheOthers() async throws {
        let unreadable = game(day: 1), failing = game(day: 2), last = game(day: 3)
        let desk = desk(GatedAnalyzer(fails: true), unreadable: [unreadable.id])
        desk.workAhead(on: [unreadable, failing, last])
        #expect(desk.ahead?.record.id == failing.id)
        await eventually("gescheitert") { desk.ahead?.state == .failed }
        desk.workAhead(on: [unreadable, failing, last])
        #expect(desk.ahead?.record.id == last.id)
    }
}
