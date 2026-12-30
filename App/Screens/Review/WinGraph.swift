import Analysis
import ChessDomain
import SwiftUI
import UIKit

/// Gewinnchance des Nutzers über die Partie. Streichen wählt einen Zug, Antippen den nächsten Punkt.
struct WinGraph: View {
    var review: GameReview
    /// Punkte auf der Kurve, je Zug mit seiner Farbe.
    var marks: [(ply: Int, color: Color)]
    var player: Side
    var title: String
    var ply: Int
    var select: (Int) -> Void

    var body: some View {
        let values = review.winChances(for: player)
        GeometryReader { proxy in
            WinCurve(values: values, marks: marks, ply: ply)
                .contentShape(Rectangle())
                .gesture(SidewaysPan { pick($0, proxy.size) })
                .onTapGesture { pick(markNear($0.x, proxy.size) ?? $0.x, proxy.size) }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .panel(12)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(values.indices.contains(ply) ? "\(Int(values[ply].rounded())) Prozent" : "")
        .accessibilityAdjustableAction { select(ply + ($0 == .increment ? 1 : -1)) }
    }

    /// In langen Partien liegen die Züge enger als ein Finger breit ist. Getippt gilt deshalb der nächste Punkt.
    private func markNear(_ x: CGFloat, _ size: CGSize) -> CGFloat? {
        marks.map { size.width * CGFloat($0.ply + 1) / CGFloat(max(review.moves.count, 1)) }
            .filter { abs($0 - x) <= 22 }
            .min { abs($0 - x) < abs($1 - x) }
    }

    private func pick(_ x: CGFloat, _ size: CGSize) { select(Int((x / size.width * CGFloat(review.moves.count)).rounded())) }
}

/// Die Kurve selbst: 100 ist oben, die Mitte gestrichelt.
struct WinCurve: View {
    /// Gewinnchance vor dem ersten und nach jedem Zug.
    var values: [Double]
    /// Punkte auf der Kurve, je Zug mit seiner Farbe.
    var marks: [(ply: Int, color: Color)]
    var ply: Int
    var thickness: CGFloat = 1.5

    var body: some View {
        Canvas { context, size in
            func x(_ ply: Int) -> CGFloat { size.width * CGFloat(ply) / CGFloat(max(values.count - 1, 1)) }
            let points = values.enumerated().map { CGPoint(x: x($0), y: size.height * (1 - $1 / 100)) }
            let radius = 2.5 + thickness
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            points.forEach { area.addLine(to: $0) }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            context.fill(area, with: .color(.ink.opacity(0.16)))
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.ink), style: .init(lineWidth: thickness, lineJoin: .round))
            var middle = Path()
            middle.addLines([CGPoint(x: 0, y: size.height / 2), CGPoint(x: size.width, y: size.height / 2)])
            context.stroke(middle, with: .color(.inkMuted.opacity(0.5)), style: .init(lineWidth: 1, dash: [3, 4]))
            var cursor = Path()
            cursor.addLines([CGPoint(x: x(ply), y: 0), CGPoint(x: x(ply), y: size.height)])
            context.stroke(cursor, with: .color(.ink), lineWidth: 1)
            for (index, color) in marks where points.indices.contains(index + 1) {
                // Am Rand bleibt der Punkt ganz zu sehen.
                let point = CGPoint(x: min(max(points[index + 1].x, radius), size.width - radius), y: min(max(points[index + 1].y, radius), size.height - radius))
                context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(color))
            }
        }
    }
}

/// Waagerechtes Streichen. Beginnt der Finger senkrecht, rollt die Seite: Eine `DragGesture` ließe ihr das hier nicht.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.state == .began || recognizer.state == .changed { onChange(context.converter.localLocation.x) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
    }
}
