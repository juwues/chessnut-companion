import PlaySession
import Testing

@Suite struct TapGateTests {
    @Test func eachTapIsAnsweredOnce() {
        var gate = TapGate()
        #expect(gate.begin() == nil)
        gate.tap()
        #expect(gate.begin() == 1)
        #expect(gate.begin() == nil)
    }

    @Test func tapsWhileBusyAreIgnored() {
        var gate = TapGate()
        gate.tap()
        gate.tap()
        #expect(gate.taps == 1)
        _ = gate.begin()
        gate.tap()
        #expect(gate.taps == 1)
        gate.finish(1)
        gate.tap()
        #expect(gate.taps == 2)
    }

    /// Die Aufgabe des ersten Tipps lebt nach der Überraschung weiter und räumt erst auf, wenn der zweite sie abbricht.
    @Test func lateCleanupOfTheFirstDoesNotFreeTheSecond() {
        var gate = TapGate()
        gate.tap()
        _ = gate.begin()
        gate.finish(1)
        gate.tap()
        #expect(gate.begin() == 2)
        gate.finish(1)
        gate.tap()
        #expect(gate.taps == 2)
        gate.finish(2)
        gate.tap()
        #expect(gate.taps == 3)
    }
}
