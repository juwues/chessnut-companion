import ChessDomain
import Coach
import SwiftUI

/// Pfeile und Feldmarken des Coachs.
struct AnnotationLayer: View {
    var annotation: BoardAnnotation
    var bottom: Side

    var body: some View {
        Canvas { context, size in
            let cell = size.width / 8
            for mark in annotation.marks {
                let rect = mark.square.rect(cell: cell, bottom: bottom).insetBy(dx: cell * 0.07, dy: cell * 0.07)
                context.stroke(Path(ellipseIn: rect), with: .color(mark.tone.color.opacity(0.95)), lineWidth: cell * 0.08)
            }
            for arrow in annotation.arrows {
                let from = arrow.from.rect(cell: cell, bottom: bottom).center, to = arrow.to.rect(cell: cell, bottom: bottom).center
                context.fill(Self.path(from: from, to: to, cell: cell), with: .color(arrow.tone.color.opacity(0.88)))
            }
        }
        .accessibilityHidden(true)
    }

    static func path(from: CGPoint, to: CGPoint, cell: CGFloat) -> Path {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 0 else { return Path() }
        // Entlang der x-Achse gezeichnet und dann gedreht.
        let start = cell * 0.3, tip = length - cell * 0.08, neck = tip - cell * 0.36
        let shaft = cell * 0.085, head = cell * 0.23
        var path = Path()
        path.addLines([
            CGPoint(x: start, y: -shaft), CGPoint(x: neck, y: -shaft), CGPoint(x: neck, y: -head),
            CGPoint(x: tip, y: 0),
            CGPoint(x: neck, y: head), CGPoint(x: neck, y: shaft), CGPoint(x: start, y: shaft),
        ])
        path.closeSubpath()
        return path.applying(CGAffineTransform(translationX: from.x, y: from.y).rotated(by: atan2(to.y - from.y, to.x - from.x)))
    }
}

extension BoardAnnotation.Tone {
    var color: Color {
        switch self {
        case .good: Color(red: 0.20, green: 0.48, blue: 0.27)
        case .bad: Color(red: 0.76, green: 0.24, blue: 0.18)
        case .neutral: Color(red: 0.16, green: 0.36, blue: 0.56)
        }
    }
}
