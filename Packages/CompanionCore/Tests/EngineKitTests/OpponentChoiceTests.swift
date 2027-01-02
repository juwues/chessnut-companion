import EngineKit
import Foundation
import Testing

@Suite struct OpponentChoiceTests {
    /// Stockfish beginnt höher. Wer zurückwechselt, bekommt seine Stärke wieder.
    @Test func keepsTheWishedStrengthAcrossEngines() {
        var choice = OpponentChoice(.maia(.small, elo: 837))
        choice.engine = .stockfish
        #expect(choice.config == .stockfish(elo: 1320))
        choice.engine = .maia
        #expect(choice.config == .maia(.small, elo: 837))
    }

    /// Eine einzelne Partie mit anderer Engine ändert an der Vorliebe nur die Stärke.
    @Test func oneGameWithAnotherEngine() {
        var preference = OpponentChoice(.maia(.medium, elo: 1500))
        var game = preference
        game.engine = .stockfish
        game.wish = nil
        #expect(game.config == .stockfish(elo: nil))
        preference.wish = game.wish
        #expect(preference.config == .maia(.medium, elo: 2600))
    }

    @Test func tellsWhenAnEngineCannotPlayTheWish() {
        var choice = OpponentChoice(.maia(.small, elo: 1200))
        #expect(choice.adjustment == nil)
        choice.engine = .stockfish
        #expect(choice.adjustment == .stronger(from: 1320))
        choice.wish = nil
        #expect(choice.adjustment == nil)
        choice.engine = .maia
        #expect(choice.adjustment == .weaker(to: 2600))
        choice.wish = 2900
        #expect(choice.adjustment == .weaker(to: 2600))
    }

    @Test(arguments: [OpponentConfig.maia(.large, elo: 1437), .stockfish(elo: 2000), .stockfish(elo: nil)])
    func roundTrips(opponent: OpponentConfig) throws {
        let choice = OpponentChoice(opponent)
        #expect(choice.config == opponent)
        #expect(try JSONDecoder().decode(OpponentChoice.self, from: JSONEncoder().encode(choice)) == choice)
    }

    @Test func warnsOnlyWhenNoticeablyStronger() {
        #expect(OpponentChoice(.stockfish(elo: 800)).isTooStrong)
        #expect(!OpponentChoice(.stockfish(elo: 1200)).isTooStrong)
        #expect(!OpponentChoice(.stockfish(elo: nil)).isTooStrong)
        #expect(!OpponentChoice(.maia(.small, elo: 800)).isTooStrong)
    }
}
