import SwiftUI

enum CoachMood: String, CaseIterable {
    case calm, thinking, pleased, concerned

    var imageName: String { "coach" + rawValue.capitalized }
}

/// Der Coach: ein Springer mit Gesicht. Reine Zierde, die Aussage steht immer im Text daneben.
struct CoachFigure: View {
    var size: CGFloat = 44
    var mood: CoachMood = .calm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(mood.imageName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            // Einmaliges Nicken beim Wechsel. Keine Dauerbewegung, die lenkt vom Brett ab.
            .keyframeAnimator(initialValue: 0.0, trigger: mood) { view, angle in
                view.rotationEffect(.degrees(reduceMotion ? 0 : angle), anchor: .bottom)
            } keyframes: { _ in
                CubicKeyframe(6, duration: 0.14)
                CubicKeyframe(-2, duration: 0.14)
                CubicKeyframe(0, duration: 0.16)
            }
            .accessibilityHidden(true)
    }
}

enum CoachBubbleStyle {
    /// Kleine Figur links, für Hinweise neben anderem Inhalt.
    case compact
    /// Große Figur über der Blase, wenn der Coach im Mittelpunkt steht.
    case large
}

/// Coach mit Sprechblase. Die Blase wächst mit ihrem Inhalt.
struct CoachBubble<Content: View>: View {
    var style: CoachBubbleStyle = .compact
    var mood: CoachMood = .calm
    /// Bei `.large` neben der Figur, bei `.compact` als erste Zeile in der Blase.
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            switch style {
            case .compact:
                HStack(alignment: .top, spacing: 12) {
                    CoachFigure(size: 48, mood: mood)
                    bubble(.leading(24)) {
                        if let title { heading(title).font(.headline) }
                        content
                    }
                }
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        CoachFigure(size: 104, mood: mood)
                        if let title { heading(title).font(.title2.weight(.semibold)) }
                    }
                    bubble(.top(72)) { content }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Coach")
    }

    private func heading(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func bubble(_ tail: SpeechBubble.Tail, @ViewBuilder _ inner: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: inner)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background { SpeechBubble(tail: tail).fill(Color.surface).stroke(Color.outline, lineWidth: 1) }
    }
}

/// Abgerundetes Rechteck mit Zipfel. Der Zipfel ragt über den Rahmen hinaus.
struct SpeechBubble: Shape {
    enum Tail: Hashable, Sendable {
        /// Links, in diesem Abstand von oben.
        case leading(CGFloat)
        /// Oben, in diesem Abstand von links.
        case top(CGFloat)
    }

    var tail: Tail

    func path(in rect: CGRect) -> Path {
        let body = Path(roundedRect: rect, cornerRadius: 16, style: .continuous)
        var tip = Path()
        switch tail {
        case .leading(let y):
            tip.addLines([
                CGPoint(x: rect.minX + 2, y: rect.minY + y - 8), CGPoint(x: rect.minX - 9, y: rect.minY + y),
                CGPoint(x: rect.minX + 2, y: rect.minY + y + 8),
            ])
        case .top(let x):
            tip.addLines([
                CGPoint(x: rect.minX + x - 10, y: rect.minY + 2), CGPoint(x: rect.minX + x + 2, y: rect.minY - 12),
                CGPoint(x: rect.minX + x + 12, y: rect.minY + 2),
            ])
        }
        tip.closeSubpath()
        return body.union(tip)
    }
}
