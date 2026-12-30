import ChessDomain
import Coach
import EngineKit
import Foundation
@testable import PlaySession
import Testing

@Suite struct CoachAllowanceTests {
    private let opponent = OpponentConfig.maia(.small, elo: 1500)
    private func game(clock: TimeControl? = nil) -> GameRecord { GameRecord(opponent: opponent, playerSide: .white, timeControl: clock) }

    @Test func theFirstTwoGamesWithQuestionsStayUnlimited() {
        var allowance = CoachAllowance()
        let games = (0..<3).map { _ in game() }
        for game in games {
            #expect(allowance.isUnlimited(in: game) == (game.id != games[2].id))
            allowance.count(game)
        }
        // Auch wenn man sie später fortsetzt.
        #expect(games.map { allowance.isUnlimited(in: $0) } == [true, true, false])
    }

    @Test func aGameCountsOnlyOnce() {
        var allowance = CoachAllowance()
        let first = game()
        for _ in 0..<5 { allowance.count(first) }
        #expect(allowance.isUnlimited(in: game()))
    }

    /// Ein Fenster kostete Bedenkzeit, und zu zweit liest der andere mit.
    @Test func gamesWithAClockOrAPartnerHaveNoLimitAndDoNotCount() {
        var allowance = CoachAllowance()
        let timed = game(clock: TimeControl(minutes: 5)), shared = GameRecord(opponent: nil, playerSide: .white)
        let nearby = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white, help: .both, helpLimit: nil), isHost: true, partnerName: nil))
        for game in [timed, shared, nearby] { allowance.count(game) }
        #expect(allowance == CoachAllowance())
        for _ in 0..<2 { allowance.count(game()) }
        #expect(!allowance.isUnlimited(in: game()))
        for game in [timed, shared, nearby] { #expect(allowance.isUnlimited(in: game)) }
    }

    @Test func theFirstQuestionAndTheBetterMoveAreAlwaysFree() {
        for question in TalkQuestion.allCases { #expect(CoachAllowance.isFree(question, after: [])) }
        #expect(CoachAllowance.isFree(.better, after: [.refutation]))
        #expect(!CoachAllowance.isFree(.objection, after: [.better]))
        #expect(!CoachAllowance.isFree(.continuation, after: [.better]))
        #expect(!CoachAllowance.isFree(.continuation, after: [.refutation, .better]))
    }

    @Test func itSurvivesARestart() throws {
        var allowance = CoachAllowance()
        let first = game()
        allowance.count(first)
        allowance.count(game())
        let restored = try JSONDecoder().decode(CoachAllowance.self, from: JSONEncoder().encode(allowance))
        #expect(restored.isUnlimited(in: first))
        #expect(!restored.isUnlimited(in: game()))
    }

    @Test func withoutThePackageTheBoardIsGreen() {
        #expect(BoardStyle.allCases.filter { !$0.isInPackage } == [.green])
        for style in BoardStyle.allCases {
            #expect(style.shown(isUnlocked: true) == style)
            #expect(style.shown(isUnlocked: false) == .green)
        }
    }
}
