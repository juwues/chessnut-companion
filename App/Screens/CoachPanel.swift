import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach während der Partie. Eine einzige Sprechblase, die mit jeder Nachricht wächst.
struct CoachPanel: View {
    let session: GameSession
    /// Vorsatz, an den der Coach vor dem ersten Zug erinnert.
    var reminder: Resolution?

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let talk = session.talk {
                // Zu zweit lesen beide mit, da muss klar sein, wer „du“ ist.
                CoachBubble(mood: mood(talk), title: session.isTwoPlayer ? "Für \(session.name(of: talk.side))" : nil) {
                    if talk.isOpen { conversation(talk) } else { nudge(talk) }
                }
                if talk.isOpen { answers(talk).padding(.top, 8) }
            } else if session.hintFailed {
                Text("Der Coach kann die Stellung gerade nicht prüfen.").foregroundStyle(Color.inkMuted)
            } else if let reminder {
                CoachBubble(title: "Dein Vorsatz") { Text(reminder.advice).fixedSize(horizontal: false, vertical: true) }
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: session.talk)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: reminder)
        .sensoryFeedback(.impact(weight: .light), trigger: session.talk?.teaser) { _, new in new != nil }
        .onChange(of: session.talk?.teaser) { _, teaser in
            // Wird vorgelesen, hört man es schon.
            if let teaser, !model.settings.readAloud.contains(.coach) { AccessibilityNotification.Announcement("Coach: \(teaser)").post() }
        }
    }

    private func mood(_ talk: CoachTalk) -> CoachMood {
        if talk.isWaiting { return .thinking }
        return talk.kind == .mistake ? .concerned : .calm
    }

    /// Zugeklappt: eine Zeile, die man auch übergehen kann.
    private func nudge(_ talk: CoachTalk) -> some View {
        // Bei sehr großer Schrift bekommt der Text die ganze Breite, sonst bliebe je Zeile ein Wort.
        let isLarge = typeSize.isAccessibilitySize
        // Pfeil und Kreuz teilen sich dann die Zeile darunter.
        let layout = isLarge ? AnyLayout(ZStackLayout(alignment: .bottomTrailing)) : AnyLayout(HStackLayout(spacing: 4))
        let label = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { session.openTalk() } label: {
                label {
                    Text(talk.teaser ?? "").multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted).frame(minHeight: isLarge ? 44 : nil)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Zeigt den ganzen Hinweis")
            .accessibilityIdentifier("coach-meldung")
            Button { session.closeTalk() } label: {
                Image(systemName: "xmark").frame(width: 32, height: 32).background {
                    if let pause = session.opponentPause { CountdownRing(range: pause) }
                }
            }
            .buttonStyle(.quiet)
            .accessibilityLabel("Hinweis schließen")
            .accessibilityHint(session.opponentPause == nil ? "" : "Dein Gegner zieht dann sofort")
        }
    }

    @ViewBuilder private func conversation(_ talk: CoachTalk) -> some View {
        ForEach(Array(talk.messages.enumerated()), id: \.offset) { index, message in
            CoachParagraphs(message.text)
                .foregroundStyle(index == talk.messages.count - 1 ? Color.ink : Color.inkMuted)
                .accessibilityIdentifier("coach-nachricht-\(index + 1)")
        }
        if let outage = talk.outage {
            Text(outage.fallbackText).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        if talk.isWaiting { TypingIndicator().transition(.sentence) }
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
