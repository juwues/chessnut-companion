import PlaySession
import SwiftUI

/// Das schräge Licht beim Start der App. Was es trifft, rechnet in den Maßen des ganzen Bildschirms, so ist es überall dasselbe Licht.
struct PassingLight {
    var arrival: AppArrival
    var screen: CGSize

    /// Richtung, in die es zieht: nach rechts und etwas nach unten.
    private static let way = CGVector(dx: 0.927, dy: 0.375)

    /// Wo das Licht gerade ankommt, als Anteil des Wegs über den Bildschirm. In der Mitte etwas schneller.
    private static func edge(_ progress: Double) -> Double {
        -0.02 + 1.16 * (0.6 * progress + 0.4 * progress * progress * (3 - 2 * progress))
    }

    /// Deckt zu, was es noch nicht erreicht hat.
    func veil(_ progress: Double) -> LinearGradient {
        let edge = Self.edge(progress)
        return band(from: edge - 0.14, to: edge + 0.12, in: CGRect(origin: .zero, size: screen),
                    stops: [.init(color: .ground.opacity(0), location: 0), .init(color: .ground, location: 1)])
    }

    /// Auf dem Namen. Dunkel ist die Schrift schon fast weiß, deshalb wird sie erst im Licht ganz hell.
    func onText(_ progress: Double, in frame: CGRect, isDark: Bool) -> LinearGradient {
        let edge = Self.edge(progress) - 0.12
        let sides = isDark ? Color(red: 0.902, green: 0.910, blue: 0.875) : Color(red: 0.482, green: 0.565, blue: 0.514)
        let ahead = isDark ? Color(red: 0.604, green: 0.620, blue: 0.584) : Color.ink
        return band(from: edge - 0.08, to: edge + 0.08, in: frame,
                    stops: [.init(color: .ink, location: 0), .init(color: sides, location: 0.29), .init(color: .white, location: 0.5),
                            .init(color: sides, location: 0.71), .init(color: ahead, location: 1)])
    }

    /// Wo das Brett heller ist.
    func onBoard(_ progress: Double, in frame: CGRect) -> LinearGradient {
        let edge = Self.edge(progress) - 0.12
        return band(from: edge - 0.13, to: edge + 0.13, in: frame,
                    stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.95), location: 0.5), .init(color: .white.opacity(0), location: 1)])
    }

    /// Ein Streifen quer zum Weg. Davor und dahinter gelten seine Ränder weiter.
    private func band(from start: Double, to end: Double, in frame: CGRect, stops: [Gradient.Stop]) -> LinearGradient {
        let length = screen.width * Self.way.dx + screen.height * Self.way.dy
        let point = { (part: Double) in
            UnitPoint(x: (screen.width / 2 + Self.way.dx * length * (part - 0.5) - frame.minX) / max(1, frame.width),
                      y: (screen.height / 2 + Self.way.dy * length * (part - 0.5) - frame.minY) / max(1, frame.height))
        }
        return LinearGradient(stops: stops, startPoint: point(start), endPoint: point(end))
    }
}

extension EnvironmentValues {
    /// Nur auf der Startseite, für das Brett dort.
    @Entry var passingLight: PassingLight?
}

/// Liegt beim Start der App über allem, bis das Licht durch ist. Ein Tipp holt sofort den Rest, und was noch zugedeckt war, blendet mit ihm ein.
struct ArrivalVeil: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Wie weit das Licht beim Tippen war.
    @State private var stopped: Double?

    var body: some View {
        let arrival = model.arrival
        let isCovering = arrival.step < .introducing
        if isCovering || stopped != nil {
            GeometryReader { proxy in
                TimelineView(.animation(paused: arrival.step != .light)) { context in
                    let progress = stopped ?? arrival.light(at: context.date)
                    if arrival.hasBoard {
                        Color.clear
                    } else if reduceMotion {
                        Color.ground.opacity(1 - min(1, progress * 4))
                    } else {
                        Rectangle().fill(PassingLight(arrival: arrival, screen: proxy.size).veil(progress))
                    }
                }
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                stopped = arrival.light(at: .now)
                arrival.hurry()
            }
            .allowsHitTesting(isCovering)
            .accessibilityHidden(true)
            .opacity(isCovering ? 1 : 0)
            .animation(.page, value: isCovering)
        }
    }
}

/// Das Licht auf dem Brett, als Maske für dessen helleres Bild.
struct LightOnBoard: View {
    var light: PassingLight

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { context in
                Rectangle().fill(light.onBoard(light.arrival.light(at: context.date), in: proxy.frame(in: .global)))
            }
        }
        .opacity(reduceMotion ? 0 : 1)
    }
}
