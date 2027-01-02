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

    private func reached(_ step: AppArrival.Step, _ arrival: AppArrival) async throws -> Bool {
        let end = ContinuousClock.now + .seconds(60)
        while arrival.step < step, .now < end { try await Task.sleep(for: .milliseconds(2)) }
        return arrival.step == step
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
    @Test(arguments: [AppArrival.Sight.covered, .behindIntro, .background]) func waitsUntilSomeoneLooks(_ sight: AppArrival.Sight) async throws {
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

    /// Losspielen kann man nach gut einer Sekunde, und das Wort auf dem Knopf steht lang genug zum Lesen.
    @Test(arguments: [AppArrival.marks, AppArrival.calmMarks]) func lastsAMoment(_ marks: [Mark<AppArrival.Step>]) throws {
        #expect(marks.map(\.step) == [.waiting, .light, .introducing, .settled])
        #expect(marks.map(\.time) == marks.map(\.time).sorted())
        let times = marks.map(\.time.inSeconds)
        #expect(times[1] == 0 && times[2] < 1.5)
        #expect((1.5...3.5).contains(times[3] - times[2]))
    }

    @Test func lightIsGoneBeforeTheRestArrives() throws {
        let rest = try #require(AppArrival.marks.first { $0.step == .introducing })
        #expect(AppArrival.lightLength <= rest.time)
    }

    @Test func lightCrossesOnce() async throws {
        let arrival = AppArrival(marks: [Mark(step: .waiting, time: .zero), Mark(step: .light, time: .zero), Mark(step: .settled, time: .seconds(600))])
        #expect(arrival.light(at: Date.now) == 0)
        arrival.see(.visible)
        #expect(arrival.light(at: Date.now + 5) == 0, "Es hat noch nicht begonnen")
        #expect(try await reached(.light, arrival))
        #expect(arrival.light(at: Date.now - 60) == 0)
        #expect(arrival.light(at: Date.now + 60) == 1)
        arrival.see(.background)
        #expect(arrival.light(at: Date.now) == 1)
    }

    @Test func boardStandsBehindTheIntroduction() {
        let arrival = AppArrival()
        #expect(!arrival.hasBoard)
        arrival.see(.behindIntro)
        #expect(arrival.hasBoard)
        #expect(arrival.step == .waiting)
    }

    @Test func tapBringsTheRest() async throws {
        let arrival = AppArrival(marks: [Mark(step: .waiting, time: .zero), Mark(step: .light, time: .zero), Mark(step: .introducing, time: .seconds(600)),
                                         Mark(step: .settled, time: .seconds(600) + .milliseconds(80))])
        arrival.see(.visible)
        arrival.hurry()
        #expect(arrival.step == .introducing)
        #expect(arrival.light(at: Date.now) == 1)
        #expect(try await settled(arrival))
        #expect(!arrival.isCutShort)
    }

    @Test func finishesAtOnceWhenSomethingElseMatters() {
        let arrival = AppArrival()
        arrival.finish()
        #expect(arrival.step == .settled)
        #expect(arrival.isCutShort)
        arrival.see(.visible)
        #expect(arrival.step == .settled)
    }

    /// iOS hat die App im Hintergrund beendet: Kurz danach ist es kein neuer Start. Eine verstellte Uhr zählt nicht.
    @Test(arguments: [(nil, true), (60, false), (599, false), (601, true), (-60, true)] as [(Double?, Bool)])
    func isAStartOnlyAfterAWhile(_ ago: Double?, appears: Bool) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let arrival = AppArrival(lastUse: ago.map { now - $0 }, now: now)
        #expect((arrival.step == .waiting) == appears)
        #expect((arrival.step == .settled) == !appears)
    }
}
