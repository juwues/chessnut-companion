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

/// Die nächste Nachricht des Coachs ist unterwegs.
struct ThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.title2.weight(.bold))
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
            .foregroundStyle(Color.inkMuted)
            .frame(minHeight: 24)
            .accessibilityLabel("Coach überlegt")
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

/// Vorgeschlagene Frage. Antippen macht daraus die Nachricht des Nutzers, an derselben Stelle und in derselben Form.
struct SuggestedQuestion: View {
    var text: String
    var isAsked: Bool
    var ask: () -> Void

    var body: some View {
        SuggestionPill(text: text, isAsked: isAsked, action: ask).padding(.leading, 48).onUserSide()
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
    var isAsked = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .foregroundStyle(isAsked ? .white : Color.action)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                // Zuletzt, sonst schrumpfte der Rahmen in einer langen Karte auf die Mindesthöhe.
                .fixedSize(horizontal: false, vertical: true)
                .background(isAsked ? Color.active : Color.action.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(isAsked)
        .accessibilityLabel(isAsked ? "Du: \(text)" : text)
    }
}

extension View {
    /// Antwortmöglichkeiten des Nutzers stehen auf seiner Seite.
    func onUserSide() -> some View { frame(maxWidth: .infinity, alignment: .trailing) }
}
