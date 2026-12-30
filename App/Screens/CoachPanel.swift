import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach während der Partie. Eine einzige Sprechblase, die mit jeder Nachricht wächst.
struct CoachPanel: View {
    let session: GameSession
    /// Vorsatz, an den der Coach vor dem ersten Zug erinnert.
    var reminder: Resolution?
    /// Ältere Nachrichten sind ausgeblendet, wenn sonst das Brett aus dem Bild rutschte.
    var page = TalkPage()

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let talk = session.talk {
                CoachBubble(mood: mood(talk), title: title(talk)) {
                    if talk.isOpen { conversation(talk).transition(.rearranged) } else { nudge(talk).transition(.rearranged) }
                }
                // Was darin neu ist, wandert so mit der Blase mit.
                .geometryGroup()
                .transition(.rearranged)
                // Mit jedem Schritt wechseln die Knöpfe Zahl und Platz. Als neue Reihe schiebt sich keiner über den anderen.
                if talk.isOpen { answers(talk).padding(.top, 8).id(Choice(next: talk.next, questions: talk.questions, locked: talk.lockedQuestion)).transition(.rearranged) }
            } else if let remark = session.remark {
                CoachBubble(mood: remark.isPraise && remark.messages.count == 1 ? .pleased : .calm, title: reader(remark.side)) { closable(remark) }
                    .geometryGroup()
                    .accessibilityAction(.escape) { session.closeRemark() }
                    .transition(.rearranged)
            } else if session.hintFailed {
                Text("Jess kann die Stellung gerade nicht prüfen.").foregroundStyle(Color.inkMuted).transition(.rearranged)
            } else if let reminder {
                CoachBubble(title: "Dein Vorsatz") { Text(reminder.advice).fixedSize(horizontal: false, vertical: true) }
                    .transition(.rearranged)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: session.talk?.teaser) { _, new in new != nil }
        // Erst danach, damit die Überschrift nicht mitten im Gespräch verschwindet.
        .onChange(of: session.talk == nil) { _, isOver in if isOver, introducesJess { model.settings.knowsJess = true } }
        .onChange(of: session.talk?.teaser) { _, teaser in
            if let teaser { announce(teaser) }
        }
        .onChange(of: session.remark?.messages) { _, messages in if let new = messages?.last { announce(new.text) } }
    }

    private func announce(_ text: String) {
        // Wird vorgelesen, hört man es schon.
        if !model.settings.readAloud.contains(.coach) { AccessibilityNotification.Announcement("Jess: \(text)").post() }
    }

    /// Zu zweit lesen beide mit, da muss klar sein, wer „du“ ist.
    private func reader(_ side: Side) -> String? { session.isTwoPlayer ? "Für \(session.name(of: side))" : nil }

    private func title(_ talk: CoachTalk) -> String? {
        if introducesJess { return "Hi, ich bin Jess, dein Coach" }
        let reader = reader(talk.side)
        let left = talk.kind == .mistake ? session.messagesLeft(for: talk.side).map(HelpText.messagesAfterThis) : nil
        guard let reader, let left else { return reader ?? left.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
        return "\(reader), \(left)"
    }

    /// Wer die Einführung übersprungen hat, erfährt es hier. Zu zweit gehört der Platz dem Namen, für den die Nachricht ist.
    private var introducesJess: Bool { !session.isTwoPlayer && !model.settings.knowsJess }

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
                    ZStack(alignment: .leading) {
                        // Hält den Platz, sonst rückte alles darüber, wenn der Gegner zieht.
                        teaser(talk.teaser ?? "").opacity(session.isTalkMissed ? 0 : 1)
                        if session.isTalkMissed { teaser(Self.missed).transition(.opacity) }
                    }
                    .animation(.fade, value: session.isTalkMissed)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted).frame(minHeight: isLarge ? 44 : nil)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(session.isTalkMissed ? Self.missed : talk.teaser ?? "")
            .accessibilityHint(session.isTalkMissed ? "Zeigt ihn mit der Stellung vor dem Gegnerzug" : "Zeigt den ganzen Hinweis")
            .accessibilityIdentifier("coach-meldung")
            Button { session.closeTalk() } label: {
                Image(systemName: "xmark").frame(width: 32, height: 32).background {
                    if let pause = session.opponentPause ?? session.missedTalkTime { CountdownRing(range: pause) }
                }
            }
            .buttonStyle(.quiet)
            .accessibilityLabel("Hinweis schließen")
            .accessibilityHint(session.opponentPause == nil ? "" : "Dein Gegner zieht dann sofort")
        }
    }

    private static let missed = "Verpassten Hinweis ansehen"

    private func teaser(_ text: String) -> some View {
        Text(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Hier gibt es nichts zu antworten, nur zu schließen. Dann gehört der Platz wieder dem Brett.
    private func closable(_ remark: CoachRemark) -> some View {
        // Bei sehr großer Schrift steht das Kreuz darunter, wie bei der Meldung.
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        return layout {
            paragraphs(remark.messages, name: "bemerkung").frame(maxWidth: .infinity, alignment: .leading)
            Button { session.closeRemark() } label: { Image(systemName: "xmark") }
                .buttonStyle(.quiet)
                .accessibilityLabel("Hinweis schließen")
                // Die Fläche zum Tippen ragt in den Rand der Blase, damit das Kreuz auf Höhe der ersten Zeile steht.
                .padding(.vertical, isLarge ? 0 : -11)
        }
    }

    private func conversation(_ talk: CoachTalk) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            paragraphs(talk.messages, from: page.first, name: "nachricht")
            if let outage = talk.outage {
                Text(outage.fallbackText).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            if talk.isWaiting { TypingIndicator().transition(.rearranged) }
        }
    }

    /// Was schon gesagt ist, wird leiser.
    private func paragraphs(_ messages: [CoachMessage], from first: Int = 0, name: String) -> some View {
        // Mehr Platz als zwischen zwei Absätzen, damit man sieht, wo die neue Antwort beginnt.
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(messages.enumerated()).dropFirst(first), id: \.offset) { index, message in
                CoachParagraphs(message.text)
                    .foregroundStyle(index == messages.count - 1 ? Color.ink : Color.inkMuted)
                    .accessibilityIdentifier("coach-\(name)-\(index + 1)")
                    .id(Self.place(ofMessage: index))
                    .transition(.rearranged)
            }
        }
    }

    /// Dorthin rollt die Partie, wenn das ganze Gespräch nicht auf den Bildschirm passt.
    static func place(ofMessage index: Int) -> String { "coach-\(index)" }

    /// Womit das Gespräch weitergehen kann.
    private struct Choice: Hashable {
        var next: CoachTalk.NextStep?
        var questions: [CoachTalk.Question]
        var locked: CoachTalk.Question?
    }

    /// Was der Spieler antworten kann, auf seiner Seite des Gesprächs: erst was er fragen, dann was er tun kann.
    private func answers(_ talk: CoachTalk) -> some View {
        // Die Knöpfe darunter sind höher, als sie aussehen.
        VStack(alignment: .trailing, spacing: 4) {
            if !talk.questions.isEmpty { SuggestedQuestions(questions: talk.questions) { question in SuggestionPill(text: question.text) { session.ask(question.kind) } } }
            if let locked = talk.lockedQuestion {
                SuggestedQuestions(questions: [locked]) { question in
                    SuggestionPill(text: question.text, isLocked: true) { model.packageOccasion = .question(question.kind) }
                }
            }
            buttons(talk)
        }
    }

    private func buttons(_ talk: CoachTalk) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actions(talk); more(talk) }
            VStack(alignment: .trailing, spacing: 4) { more(talk); actions(talk) }
        }
        .onUserSide()
    }

    @ViewBuilder private func more(_ talk: CoachTalk) -> some View {
        if let next = talk.next {
            Button(title(next)) { session.showNext() }
                .buttonStyle(.compact)
                .disabled(talk.isWaiting)
        }
    }

    @ViewBuilder private func actions(_ talk: CoachTalk) -> some View {
        switch talk.kind {
        case .hint:
            Button("Schließen") { session.closeTalk() }.buttonStyle(.quiet)
        case .mistake:
            Button("Zug zurücknehmen") { session.takeBack() }.buttonStyle(.compact)
                // Am anderen Gerät muss der Gegner zustimmen, dafür braucht es ihn.
                .disabled(session.remote.map { !$0.isConnected || $0.asked != nil } ?? false)
            Button("Weiter") { session.closeTalk() }.buttonStyle(.quiet)
        }
    }

    private func title(_ step: CoachTalk.NextStep) -> String {
        switch step {
        case .idea: "Mehr verraten"
        case .solution: "Zug zeigen"
        }
    }
}
