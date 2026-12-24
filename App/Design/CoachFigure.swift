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
    @Environment(\.coachStage) private var stage

    var body: some View {
        let tilt = reduceMotion ? 0.0 : 1.0
        Image(mood.imageName)
            .resizable()
            .scaledToFit()
            .modifier(SharedFigure(stage: stage))
            .frame(width: size, height: size)
            // Einmaliges Nicken beim Wechsel. Keine Dauerbewegung, die lenkt vom Brett ab.
            .keyframeAnimator(initialValue: 0.0, trigger: mood) { view, angle in
                view.rotationEffect(.degrees(angle * tilt), anchor: .bottom)
            } keyframes: { _ in
                CubicKeyframe(6, duration: 0.14)
                CubicKeyframe(-2, duration: 0.14)
                CubicKeyframe(0, duration: 0.16)
            }
            .accessibilityHidden(true)
    }
}

/// Innerhalb eines Bereichs wandert dieselbe Figur an ihren neuen Platz, statt neu zu erscheinen.
private struct SharedFigure: ViewModifier {
    var stage: Namespace.ID?

    func body(content: Content) -> some View {
        if let stage { content.matchedGeometryEffect(id: "coach", in: stage) } else { content }
    }
}

extension EnvironmentValues {
    @Entry var coachStage: Namespace.ID?
}

enum CoachBubbleStyle {
    /// Kleine Figur links, für Hinweise neben anderem Inhalt.
    case compact
    /// Wie `compact`, aber mit größerer Figur: Der Coach führt, das Brett bleibt daneben im Blick.
    case guide
    /// Große Figur über der Blase, wenn der Coach im Mittelpunkt steht.
    case large
}

/// Coach mit Sprechblase. Die Blase wächst mit ihrem Inhalt.
struct CoachBubble<Content: View>: View {
    var style: CoachBubbleStyle = .compact
    var mood: CoachMood = .calm
    /// Bei `.large` neben der Figur, sonst als erste Zeile in der Blase.
    var title: String?
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            switch style {
            case .compact, .guide:
                // Bei sehr großer Schrift braucht der Text die Breite nötiger als die Figur.
                let size: CGFloat = style == .guide && !typeSize.isAccessibilitySize ? 76 : 48
                HStack(alignment: .top, spacing: 12) {
                    CoachFigure(size: size, mood: mood)
                    bubble(.leading(size / 2), minHeight: size) {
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

    private func bubble(_ tail: SpeechBubble.Tail, minHeight: CGFloat? = nil, @ViewBuilder _ inner: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: inner)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            // Mindestens so hoch wie die Figur, sonst säße der Zipfel bei einer Zeile in der Rundung.
            .frame(minHeight: minHeight)
            .background { SpeechBubble(tail: tail).softSurface() }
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
        let body = Path(roundedRect: rect, cornerRadius: 22, style: .continuous)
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
