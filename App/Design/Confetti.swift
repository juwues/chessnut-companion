import SwiftUI

/// Ein einzelner Wurf Konfetti, der über Ergebnis und Brett fällt und vergeht. Nur für den Sieg: Gäbe es ihn öfter, wäre er nichts Besonderes.
struct Confetti: View {
    /// So lange ist etwas zu sehen.
    static let duration: TimeInterval = 3

    /// Farben aus der App: Brett, Messing und Coach.
    private nonisolated static let colors = [
        Color(red: 0.66, green: 0.82, blue: 0.61), Color(red: 0.93, green: 0.76, blue: 0.38),
        Color(red: 0.97, green: 0.94, blue: 0.86), Color(red: 0.85, green: 0.45, blue: 0.35), Color(red: 0.37, green: 0.56, blue: 0.34),
    ]

    private struct Piece {
        let x = Double.random(in: 0.02...0.98), delay = Double.random(in: 0...0.5), fall = Double.random(in: 0.75...1.15)
        let drift = Double.random(in: -40...40), sway = Double.random(in: 6...16), phase = Double.random(in: 0...(2 * .pi))
        let spin = Double.random(in: 2...6), size = CGSize(width: .random(in: 6...9), height: .random(in: 9...14))
        let color = Confetti.colors.randomElement() ?? .white
    }

    @State private var pieces = (0..<90).map { _ in Piece() }
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                for piece in pieces {
                    let age = time - piece.delay
                    guard age > 0 else { continue }
                    var layer = context
                    let y = piece.fall * age * size.height * 0.42 - 20
                    // Vergeht über dem Brett, damit es nicht auf den Knöpfen liegt.
                    layer.opacity = min(1, max(0, (0.68 - y / size.height) / 0.2)) * min(1, max(0, (Self.duration - time) / 0.8))
                    // Papier fällt gleichmäßig und schaukelt dabei. Beschleunigt sähe es aus wie Steine.
                    layer.translateBy(x: piece.x * size.width + piece.drift * age + piece.sway * sin(piece.phase + 3 * age),
                                      y: y)
                    layer.rotate(by: .radians(piece.phase + piece.spin * age * 0.6))
                    // Das Blatt dreht sich um die eigene Achse und zeigt mal die Fläche, mal die Kante.
                    layer.scaleBy(x: 1, y: max(0.15, abs(cos(piece.phase + piece.spin * age))))
                    layer.fill(Path(roundedRect: CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2, width: piece.size.width, height: piece.size.height),
                                    cornerRadius: 1.5), with: .color(piece.color))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
