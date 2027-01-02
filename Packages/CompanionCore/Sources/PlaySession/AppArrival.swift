import Foundation
import Observation

/// Der Auftritt der Startseite nach einem echten Start der App, genau einmal. Aus einer Partie oder aus dem Hintergrund zurück
/// steht alles sofort so da wie am Ende. Hier stehen nur die Zeitpunkte, was dann zu sehen ist, entscheidet der Bildschirm.
@MainActor @Observable
public final class AppArrival {
    public enum Step: Int, Comparable, Sendable {
        /// Der Knopf fürs Bluetooth-Schachbrett sagt in einem Wort, was er tut.
        case introducing
        /// So bleibt die Startseite.
        case settled

        public static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// Was von der Startseite gerade zu sehen ist.
    public enum Sight: Equatable, Sendable {
        /// Noch nicht oder nur kurz nicht zu sehen: Die App startet erst, oder die Einführung liegt darüber.
        case covered
        case visible
        /// Eine andere Seite ist offen.
        case elsewhere
        case background
    }

    public static let marks = [Mark(step: Step.introducing, time: .zero), Mark(step: .settled, time: .milliseconds(2500))]
    /// Bis eine andere Seite die Startseite ganz verdeckt. Vorher sähe man sie noch umspringen.
    static let leaving = Duration.milliseconds(600)

    public private(set) var step: Step
    /// Der Auftritt brach ab, weil niemand mehr hinsah. Dann gehört keine Bewegung dazu, sonst liefe sie beim Zurückkommen nach.
    public private(set) var isCutShort = false
    @ObservationIgnored private let marks: [Mark<Step>]
    @ObservationIgnored private var run: Task<Void, Never>?

    public init(marks: [Mark<Step>] = AppArrival.marks) {
        self.marks = marks
        step = marks.first?.step ?? .settled
    }

    public func see(_ sight: Sight) {
        guard step != .settled, !isCutShort else { return }
        switch sight {
        case .covered: break
        case .visible: if run == nil { start() }
        case .elsewhere: cut(after: Self.leaving)
        // Startet iOS die App nur im Hintergrund, steht der Auftritt noch bevor.
        case .background: if run != nil { cut(after: .zero) }
        }
    }

    private func start() {
        let start = ContinuousClock.now
        run = Task { [weak self, marks] in
            for mark in marks.dropFirst() {
                guard (try? await Task.sleep(until: start + mark.time, clock: .continuous)) != nil else { return }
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
