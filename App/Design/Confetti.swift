import SwiftUI

/// Konfetti in zwei Würfen, aus den unteren Ecken des Bretts: gleich ein kleiner, der große auf dem Höhepunkt der Fanfare. Es steigt über
/// Ergebnis und Brett, sinkt langsam und vergeht. Nur für den Sieg: Gäbe es ihn öfter, wäre er nichts Besonderes.
struct Confetti: View {
    /// So lange ist etwas zu sehen.
    static let duration: TimeInterval = 4.5
    /// Bis zum höchsten Ton der Fanfare.
    private nonisolated static let climax = 0.92
    /// So schnell nimmt die Luft dem Papier den Schwung.
    private nonisolated static let drag = 3.1

    /// Farben aus der App: Brett, Messing und Coach.
    private nonisolated static let colors = [
        Color(red: 0.66, green: 0.82, blue: 0.61), Color(red: 0.93, green: 0.76, blue: 0.38),
        Color(red: 0.97, green: 0.94, blue: 0.86), Color(red: 0.85, green: 0.45, blue: 0.35), Color(red: 0.37, green: 0.56, blue: 0.34),
    ]

    private struct Piece {
        let isFromLeft: Bool, delay: Double, speed: CGVector
        let sinking = Double.random(in: 140...210), sway = Double.random(in: 6...16), phase = Double.random(in: 0...(2 * .pi))
        let spin = Double.random(in: 2...6), size = CGSize(width: .random(in: 6...9), height: .random(in: 9...14))
        let color = Confetti.colors.randomElement() ?? .white

        init(_ index: Int) {
            let isBig = !index.isMultiple(of: 3), angle = Double.random(in: 58...85) * .pi / 180
            let power = isBig ? Double.random(in: 1350...2600) : Double.random(in: 1000...1800)
            isFromLeft = index.isMultiple(of: 2)
            delay = (isBig ? Confetti.climax : 0) + Double.random(in: 0...0.14)
            speed = CGVector(dx: cos(angle) * power * (isFromLeft ? 1 : -1), dy: -sin(angle) * power)
        }
    }

    @State private var pieces = (0..<170).map { Piece($0) }
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                let origin = size.height * 0.69
                for piece in pieces {
                    let age = time - piece.delay
                    guard age > 0 else { continue }
                    // Der Schwung verbraucht sich, danach sinkt Papier gleichmäßig und schaukelt dabei. Beschleunigt sähe es aus wie Steine.
                    let left = exp(-Self.drag * age), way = (1 - left) / Self.drag
                    let x = (piece.isFromLeft ? -8 : size.width + 8) + piece.speed.dx * way + piece.sway * sin(piece.phase + 3 * age) * min(1, age)
                    let y = origin + (piece.speed.dy - piece.sinking) * way + piece.sinking * age
                    let isFalling = (piece.speed.dy - piece.sinking) * left + piece.sinking > 0
                    // Vergeht über dem Brett, damit es nicht auf den Knöpfen liegt.
                    let opacity = (isFalling ? min(1, max(0, (origin + 30 - y) / 120)) : 1) * min(1, max(0, (Self.duration - time) / 0.6))
                    guard opacity > 0, y > -30 else { continue }
                    var layer = context
                    layer.opacity = opacity
                    layer.translateBy(x: x, y: y)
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
