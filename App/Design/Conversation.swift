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
        Button(action: ask) {
            Text(text)
                .foregroundStyle(isAsked ? .white : Color.action)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(isAsked ? Color.active : Color.action.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(isAsked)
        .accessibilityLabel(isAsked ? "Du: \(text)" : text)
        .padding(.leading, 48)
        .onUserSide()
    }
}

extension View {
    /// Antwortmöglichkeiten des Nutzers stehen auf seiner Seite.
    func onUserSide() -> some View { frame(maxWidth: .infinity, alignment: .trailing) }
}

extension AnyTransition {
    /// Jede Nachricht kommt von der Seite dessen, der spricht.
    static func fromCoach(isReduced: Bool) -> AnyTransition { sliding(isReduced ? 0 : -24) }
    static func fromUser(isReduced: Bool) -> AnyTransition { sliding(isReduced ? 0 : 24) }

    private static func sliding(_ x: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: x)), removal: .opacity)
    }
}
