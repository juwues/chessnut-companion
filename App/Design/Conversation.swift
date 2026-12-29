import Coach
import SwiftUI

// Gespräch mit dem Coach: Er spricht links mit Figur und Blase, der Nutzer antwortet rechts.

/// Coach-Text in kurzen Absätzen.
struct CoachParagraphs: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(CoachText.paragraphs(text).enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Der Coach schreibt gerade: drei Punkte, die sich nacheinander heben, wie in Chat-Apps.
struct TypingIndicator: View {
    @State private var start = Date.now
    @ScaledMetric private var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Nach der Uhr gezeichnet statt mit `repeatForever`: Das ergriffe auch die Lage der Punkte, wenn die Blase ringsum wächst.
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            HStack(spacing: size * 0.6) {
                ForEach(0..<3) { index in
                    let lift = Self.lift(of: index, at: time)
                    // Ohne Bewegung trägt die Helligkeit allein, dafür deutlicher.
                    let rest = reduceMotion ? 0.3 : 0.7
                    Circle()
                        .fill(Color.inkMuted)
                        .frame(width: size, height: size)
                        .opacity(rest + (1 - rest) * lift)
                        .offset(y: reduceMotion ? 0 : -size * 0.5 * lift)
                }
            }
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Coach schreibt")
    }

    /// 0 in Ruhe, 1 ganz oben. Nach jeder Welle ruhen kurz alle drei, sonst wirkt es gehetzt.
    private static func lift(of index: Int, at time: TimeInterval) -> Double {
        let elapsed = time - 0.16 * Double(index)
        guard elapsed > 0 else { return 0 }
        let phase = elapsed.truncatingRemainder(dividingBy: 1.3) / 0.6
        return phase < 1 ? pow(sin(phase * .pi), 2) : 0
    }
}

/// Was der Nutzer gefragt hat.
struct UserBubble: View {
    var text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.active, in: .rect(cornerRadius: 20, style: .continuous))
            .padding(.leading, 48)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Du: \(text)")
    }
}

/// Vorgeschlagene Fragen in einer Reihe, die sich seitlich rollen lässt. So brauchen auch drei nur eine Zeile.
/// Liegt auf einem Rand von 16 und reicht darüber hinaus bis an die Kante, damit die nächste Frage angeschnitten zu sehen ist.
struct SuggestedQuestions<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Hier ist eine Frage allein breiter als der Bildschirm. Untereinander darf sie umbrechen.
            VStack(alignment: .trailing, spacing: 8) { content }.padding(.leading, 48).onUserSide()
        } else {
            ViewThatFits(in: .horizontal) {
                // Was ohne Rollen passt, steht auf der Seite des Nutzers. Ein Scrollbereich rechnete dabei den Rand nicht mit.
                HStack(spacing: 8) { content }.onUserSide()
                ScrollView(.horizontal) { HStack(spacing: 8) { content } }
                    .scrollIndicators(.hidden)
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .padding(.horizontal, -16)
            }
        }
    }
}

/// Kurze Antworten des Nutzers nebeneinander, solange sie in eine Zeile passen.
struct SuggestedReplies<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .trailing, spacing: 8) { content }
        }
        .onUserSide()
    }
}

struct SuggestionPill: View {
    var text: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .foregroundStyle(Color.action)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                // Zuletzt, sonst schrumpfte der Rahmen in einer langen Karte auf die Mindesthöhe.
                .fixedSize(horizontal: false, vertical: true)
                .background(Color.action.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

extension View {
    /// Antwortmöglichkeiten des Nutzers stehen auf seiner Seite.
    func onUserSide() -> some View { frame(maxWidth: .infinity, alignment: .trailing) }
}
