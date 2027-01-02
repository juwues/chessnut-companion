import Foundation
import Observation

/// Der Auftritt der Startseite nach einem echten Start der App, genau einmal. Aus einer Partie oder aus dem Hintergrund zurück
/// steht alles sofort so da wie am Ende. Hier stehen nur die Zeitpunkte, was dann zu sehen ist, entscheidet der Bildschirm.
@MainActor @Observable
public final class AppArrival {
    public enum Step: Int, Comparable, Sendable {
        /// Noch nichts, hinter der Einführung schon das Brett.
        case waiting
        /// Ein schräges Licht zieht über den Bildschirm und bringt Brett und Namen hervor.
        case light
        /// Der Rest ist da. Der Knopf fürs Bluetooth-Schachbrett sagt in einem Wort, was er tut.
        case introducing
        /// So bleibt die Startseite.
        case settled

        public static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// Was von der Startseite gerade zu sehen ist.
    public enum Sight: Equatable, Sendable {
        /// Noch nicht oder nur kurz nicht zu sehen: Die App startet erst.
        case covered
        /// Die Einführung liegt darüber, am Rand schaut die Startseite hervor.
        case behindIntro
        case visible
        /// Eine andere Seite ist offen.
        case elsewhere
        case background
    }

    /// Im Prototyp ausprobiert und so gewählt.
    public nonisolated static let marks = [
        Mark(step: Step.waiting, time: .zero), Mark(step: .light, time: .zero),
        Mark(step: .introducing, time: .milliseconds(1050)), Mark(step: .settled, time: .milliseconds(3900)),
    ]
    /// Mit „Bewegung reduzieren“: Brett und Name blenden ein, dann der Rest.
    public nonisolated static let calmMarks = [
        Mark(step: Step.waiting, time: .zero), Mark(step: .light, time: .zero),
        Mark(step: .introducing, time: .milliseconds(450)), Mark(step: .settled, time: .milliseconds(3300)),
    ]
    /// So lange zieht das Licht.
    public nonisolated static let lightLength = Duration.seconds(1)
    /// Bis die Einführung fort ist. Ohne Bewegung zieht danach kein Licht, auf das man warten müsste.
    nonisolated static let afterIntro = Duration.milliseconds(450)
    /// Bis eine andere Seite die Startseite ganz verdeckt. Vorher sähe man sie noch umspringen.
    nonisolated static let leaving = Duration.milliseconds(600)
    /// Manchmal beendet iOS die App im Hintergrund. Wer so kurz danach wiederkommt, war für sich nie weg.
    nonisolated static let absence = Duration.seconds(600)

    public private(set) var step: Step
    /// Der Auftritt brach ab, weil niemand mehr hinsah. Dann gehört keine Bewegung dazu, sonst liefe sie beim Zurückkommen nach.
    public private(set) var isCutShort = false
    /// Das Brett stand schon hinter der Einführung, das Licht bringt es nicht noch einmal hervor.
    public private(set) var hasBoard = false
    private var lightStart: Date?
    @ObservationIgnored private let marks: [Mark<Step>]
    @ObservationIgnored private let calmMarks: [Mark<Step>]
    @ObservationIgnored private var run: Task<Void, Never>?

    public init(marks: [Mark<Step>] = AppArrival.marks, calmMarks: [Mark<Step>] = AppArrival.calmMarks) {
        self.marks = marks
        self.calmMarks = calmMarks
        step = marks.first?.step ?? .settled
    }

    /// `lastUse`: wann die App zuletzt in den Hintergrund ging. `nil` auch, wenn man sie danach selbst beendet hat.
    public convenience init(lastUse: Date?, now: Date = .now) {
        let isBack = lastUse.map { (0..<Self.absence.inSeconds).contains(now.timeIntervalSince($0)) } ?? false
        self.init(marks: isBack ? [] : Self.marks)
    }

    public func see(_ sight: Sight, isCalm: Bool = false) {
        guard step != .settled, !isCutShort else { return }
        switch sight {
        case .covered: break
        case .behindIntro: hasBoard = true
        case .visible: if run == nil { start(isCalm ? calmMarks : marks, after: hasBoard && !isCalm ? Self.afterIntro : .zero) }
        case .elsewhere: cut(after: Self.leaving)
        // Startet iOS die App nur im Hintergrund, steht der Auftritt noch bevor.
        case .background: if run != nil { cut(after: .zero) }
        }
    }

    /// Wie weit das Licht schon gezogen ist, von 0 bis 1.
    public func light(at date: Date) -> Double {
        guard step == .light, let lightStart else { return step == .waiting ? 0 : 1 }
        return min(1, max(0, date.timeIntervalSince(lightStart) / Self.lightLength.inSeconds))
    }

    /// Jemand tippt, bevor alles da ist: Der Rest kommt sofort, das Wort auf dem Knopf behält seine Zeit.
    public func hurry() {
        guard step < .introducing, !isCutShort else { return }
        run?.cancel()
        step = .introducing
        let rest = (time(of: .settled) ?? .zero) - (time(of: .introducing) ?? .zero)
        run = Task { [weak self] in
            guard (try? await Task.sleep(for: rest)) != nil else { return }
            self?.step = .settled
        }
    }

    /// Ohne Auftritt, etwa wenn die App für eine Einladung startet.
    public func finish() {
        guard step != .settled else { return }
        cut(after: .zero)
    }

    private func time(of step: Step) -> Duration? { marks.first { $0.step == step }?.time }

    private func start(_ marks: [Mark<Step>], after delay: Duration) {
        let start = ContinuousClock.now + delay
        run = Task { [weak self] in
            for mark in marks.dropFirst() {
                guard (try? await Task.sleep(until: start + mark.time, clock: .continuous)) != nil else { return }
                if mark.step == .light { self?.lightStart = .now }
                self?.step = mark.step
            }
        }
    }

    private func cut(after delay: Duration) {
        run?.cancel()
        isCutShort = true
        // Im Hintergrund hält iOS die App gleich an, deshalb dort ohne Umweg.
        guard delay > .zero else { return step = .settled }
        run = Task { [weak self] in
            try? await Task.sleep(for: delay)
            self?.step = .settled
        }
    }
}
