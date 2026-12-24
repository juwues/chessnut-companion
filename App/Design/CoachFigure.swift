import SwiftUI

enum CoachMood: String, CaseIterable {
    case calm, thinking, pleased, concerned

    var imageName: String { "coach" + rawValue.capitalized }
}

/// Der Coach: ein Springer mit Gesicht. Reine Zierde, die Aussage steht immer im Text daneben.
struct CoachFigure: View {
    /// `nil` füllt den angebotenen Platz.
    var size: CGFloat? = 44
    var mood: CoachMood = .calm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tilt = reduceMotion ? 0.0 : 1.0
        Image(mood.imageName)
            .resizable()
            .scaledToFit()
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

/// Eine einzige Figur, die von Sprechblase zu Sprechblase wandert. Zwei überblendete wären unterwegs durchsichtig.
/// Die Blasen mit gesetztem `coachStage` halten ihr nur den Platz frei.
struct TravellingCoach: View {
    var stage: Namespace.ID
    var mood: CoachMood

    var body: some View {
        CoachFigure(size: nil, mood: mood)
            .matchedGeometryEffect(id: "coach", in: stage, isSource: false)
            .allowsHitTesting(false)
    }
}

extension EnvironmentValues {
    /// Gesetzt für die Sprechblase, an der gerade die wandernde Figur steht.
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
    @Environment(\.coachStage) private var stage

    var body: some View {
        Group {
            switch style {
            case .compact, .guide:
                // Bei sehr großer Schrift braucht der Text die Breite nötiger als die Figur.
                let size: CGFloat = style == .guide && !typeSize.isAccessibilitySize ? 76 : 48
                HStack(alignment: .top, spacing: 12) {
                    figure(size)
                    bubble(.leading(size / 2), minHeight: size) {
                        if let title { heading(title).font(.headline) }
                        content
                    }
                }
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        figure(104)
                        if let title { heading(title).font(.title2.weight(.semibold)) }
                    }
                    bubble(.top(72)) { content }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Coach")
    }

    @ViewBuilder private func figure(_ size: CGFloat) -> some View {
        if let stage {
            Color.clear.frame(width: size, height: size).matchedGeometryEffect(id: "coach", in: stage)
        } else {
            CoachFigure(size: size, mood: mood)
        }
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
