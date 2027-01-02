import Foundation
@testable import PlaySession
import Testing

@Suite struct NudgeHabitTests {
    private func answers(_ reactions: [NudgeHabit.Reaction]) -> [Bool] {
        var habit = NudgeHabit()
        return reactions.map { habit.note($0) }
    }

    @Test func asksAfterFourClosedUnreadInARow() {
        #expect(answers([.closed, .closed, .closed, .closed]) == [false, false, false, true])
    }

    /// Wer auch nur eine liest, hat etwas davon.
    @Test func readingStartsOver() {
        #expect(answers([.closed, .closed, .closed, .read, .closed, .closed, .closed, .closed]) == [false, false, false, false, false, false, false, true])
    }

    @Test func asksOnlyOnce() {
        #expect(answers(Array(repeating: .closed, count: 20)).count { $0 } == 1)
    }

    @Test func countsAcrossRestarts() throws {
        var habit = NudgeHabit()
        for _ in 0..<3 { _ = habit.note(.closed) }
        habit = try JSONDecoder().decode(NudgeHabit.self, from: JSONEncoder().encode(habit))
        let asks = habit.note(.closed)
        #expect(asks)
        habit = try JSONDecoder().decode(NudgeHabit.self, from: JSONEncoder().encode(habit))
        let asksAgain = (0..<8).map { _ in habit.note(.closed) }.contains(true)
        #expect(!asksAgain)
    }
}
