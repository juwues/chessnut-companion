import Foundation
import Testing
@testable import PlaySession

/// Spec P28: Auftritt der Startseite nach dem Start der App.
@MainActor @Suite struct AppArrivalTests {
    private func arrival(settlesAfter time: Duration = .milliseconds(80)) -> AppArrival {
        AppArrival(marks: [Mark(step: .introducing, time: .zero), Mark(step: .settled, time: time)])
    }

    /// Großzügig: Neben tausend anderen Tests kommt der Hauptthread auf einem kleinen Rechner lange nicht dran.
    private func settled(_ arrival: AppArrival, within limit: Duration = .seconds(60)) async throws -> Bool {
        let end = ContinuousClock.now + limit
        while arrival.step != .settled, .now < end { try await Task.sleep(for: .milliseconds(5)) }
        return arrival.step == .settled
    }

    @Test func settlesByItselfOnceSeen() async throws {
        let arrival = arrival()
        #expect(arrival.step == .introducing)
        arrival.see(.visible)
        #expect(arrival.step == .introducing)
        #expect(try await settled(arrival))
        #expect(!arrival.isCutShort)
    }

    /// Hinter der Einführung und beim Start im Hintergrund vergeht der Moment nicht ungesehen.
    @Test(arguments: [AppArrival.Sight.covered, .background]) func waitsUntilSomeoneLooks(_ sight: AppArrival.Sight) async throws {
        let arrival = arrival()
        arrival.see(sight)
        try await Task.sleep(for: .milliseconds(200))
        #expect(arrival.step == .introducing)
        arrival.see(.visible)
        #expect(try await settled(arrival))
        #expect(!arrival.isCutShort)
    }

    @Test func endsAtOnceInTheBackground() {
        let arrival = arrival(settlesAfter: .seconds(600))
        arrival.see(.visible)
        arrival.see(.background)
        #expect(arrival.step == .settled)
        #expect(arrival.isCutShort)
    }

    /// Wer gleich weitertippt, auch aus der Einführung heraus, findet beim Zurückkommen die fertige Seite.
    @Test(arguments: [true, false]) func endsBehindAnotherScreen(wasSeen: Bool) async throws {
        let arrival = arrival(settlesAfter: .seconds(600))
        if wasSeen { arrival.see(.visible) }
        arrival.see(.elsewhere)
        #expect(arrival.step == .introducing, "Die alte Seite ist noch zu sehen")
        arrival.see(.visible)
        #expect(try await settled(arrival))
        #expect(arrival.isCutShort)
    }

    @Test func happensOnlyOnce() async throws {
        let arrival = arrival()
        arrival.see(.visible)
        #expect(try await settled(arrival))
        for sight in [AppArrival.Sight.background, .visible, .elsewhere, .visible] { arrival.see(sight) }
        #expect(arrival.step == .settled)
    }

    /// Lang genug zum Lesen, kurz genug, um nicht darauf zu warten.
    @Test func lastsAMoment() {
        #expect(AppArrival.marks.first?.step == .introducing)
        #expect(AppArrival.marks.last?.step == .settled)
        #expect((1.5...3.5).contains(AppArrival.marks.last?.time.inSeconds ?? 0))
    }
}
