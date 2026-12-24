import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach während der Partie. Eine einzige Sprechblase, die mit jeder Nachricht wächst.
struct CoachPanel: View {
    let session: GameSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let talk = session.talk {
                CoachBubble(mood: mood(talk)) {
                    if talk.isOpen { conversation(talk) } else { nudge(talk) }
                }
                .transition(.fromCoach(isReduced: reduceMotion))
                if talk.isOpen { answers(talk).padding(.top, 8).transition(.fromUser(isReduced: reduceMotion)) }
            } else if session.hintFailed {
                Text("Der Coach kann die Stellung gerade nicht prüfen.").foregroundStyle(Color.inkMuted)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.4), value: session.talk)
        .sensoryFeedback(.impact(weight: .light), trigger: session.talk?.teaser) { _, new in new != nil }
        .onChange(of: session.talk?.teaser) { _, teaser in
            if let teaser { AccessibilityNotification.Announcement("Coach: \(teaser)").post() }
        }
    }

    private func mood(_ talk: CoachTalk) -> CoachMood {
        if talk.isWaiting { return .thinking }
        return talk.kind == .mistake ? .concerned : .calm
    }

    /// Zugeklappt: eine Zeile, die man auch übergehen kann.
    private func nudge(_ talk: CoachTalk) -> some View {
        HStack(spacing: 4) {
            Button { session.openTalk() } label: {
                HStack(spacing: 8) {
                    Text(talk.teaser ?? "").multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Zeigt den ganzen Hinweis")
            .accessibilityIdentifier("coach-meldung")
            Button { session.closeTalk() } label: { Image(systemName: "xmark") }
                .buttonStyle(.quiet)
                .accessibilityLabel("Hinweis schließen")
        }
        .transition(.opacity)
    }

    @ViewBuilder private func conversation(_ talk: CoachTalk) -> some View {
        ForEach(Array(talk.messages.enumerated()), id: \.offset) { index, message in
            CoachParagraphs(message.text)
                .foregroundStyle(index == talk.messages.count - 1 ? Color.ink : Color.inkMuted)
                .accessibilityIdentifier("coach-nachricht-\(index + 1)")
                .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 8)))
        }
        if talk.isWaiting {
            Image(systemName: "ellipsis")
                .font(.title2.weight(.bold))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                .foregroundStyle(Color.inkMuted)
                .frame(minHeight: 24)
                .accessibilityLabel("Coach überlegt")
                .transition(.opacity)
        }
    }

    /// Was der Spieler antworten kann, auf seiner Seite des Gesprächs.
    private func answers(_ talk: CoachTalk) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actions(talk); more(talk) }
            VStack(alignment: .trailing, spacing: 4) {
                more(talk)
                HStack(spacing: 8) { actions(talk) }
            }
            VStack(alignment: .trailing, spacing: 4) { more(talk); actions(talk) }
        }
        .onUserSide()
    }

    @ViewBuilder private func more(_ talk: CoachTalk) -> some View {
        if let next = talk.next {
            Button(title(next)) { session.showNext() }
                .buttonStyle(.compact)
                .disabled(talk.kind == .hint && talk.isWaiting)
        }
    }

    @ViewBuilder private func actions(_ talk: CoachTalk) -> some View {
        switch talk.kind {
        case .hint:
            Button("Schließen") { session.closeTalk() }.buttonStyle(.quiet)
        case .mistake:
            Button("Zug zurücknehmen") { session.takeBack() }.buttonStyle(.compact)
            Button("Weiter") { session.closeTalk() }.buttonStyle(.quiet)
        }
    }

    private func title(_ step: CoachTalk.NextStep) -> String {
        switch step {
        case .idea: "Mehr verraten"
        case .solution: "Zug zeigen"
        case .better: "Was wäre besser?"
        }
    }
}
