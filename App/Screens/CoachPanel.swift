import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach während der Partie. Eine einzige Sprechblase, die mit jeder Nachricht wächst.
struct CoachPanel: View {
    let session: GameSession
    /// Vorsatz, an den der Coach vor dem ersten Zug erinnert.
    var reminder: Resolution?
    var closeReminder: () -> Void = {}
    var turnOffLiveCoach: () -> Void = {}
    /// Ältere Nachrichten sind ausgeblendet, wenn sonst das Brett aus dem Bild rutschte.
    var page = TalkPage()

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let talk = session.talk {
                CoachBubble(mood: mood(talk), title: title(talk), dismiss: closeTalk(talk)) {
                    if talk.isOpen { conversation(talk).transition(.rearranged) } else { nudge(talk).transition(.rearranged) }
                }
                // Was darin neu ist, wandert so mit der Blase mit.
                .geometryGroup()
                .accessibilityAction(.escape) { session.dismissTalk() }
                .transition(.rearranged)
                // Mit jedem Schritt wechseln die Knöpfe Zahl und Platz. Als neue Reihe schiebt sich keiner über den anderen.
                if talk.isOpen, hasAnswers(talk) { answers(talk).padding(.top, 8).id(Choice(next: talk.next, questions: talk.questions, locked: talk.lockedQuestion)).transition(.rearranged) }
            } else if let remark = session.remark {
                CoachBubble(mood: remark.isPraise && remark.messages.count == 1 ? .pleased : .calm, title: reader(remark.side), dismiss: DismissButton { session.closeRemark() }) {
                    paragraphs(remark.messages, name: "bemerkung")
                }
                .geometryGroup()
                .accessibilityAction(.escape) { session.closeRemark() }
                .transition(.rearranged)
            } else if session.offersSilence {
                SilenceOffer(accept: turnOffLiveCoach, decline: session.declineSilence).transition(.rearranged)
            } else if session.hintFailed {
                Text("Jess kann die Stellung gerade nicht prüfen.").foregroundStyle(Color.inkMuted).transition(.rearranged)
            } else if let reminder {
                CoachBubble(title: "Dein Vorsatz", dismiss: DismissButton { closeReminder() }) { Text(reminder.advice).fixedSize(horizontal: false, vertical: true) }
                    .accessibilityAction(.escape) { closeReminder() }
                    .transition(.rearranged)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: session.talk?.teaser) { _, new in new != nil }
        // Erst danach, damit die Überschrift nicht mitten im Gespräch verschwindet.
        .onChange(of: session.talk == nil) { _, isOver in if isOver, introducesJess { model.settings.knowsJess = true } }
        .onChange(of: session.talk?.teaser) { _, teaser in
            if let teaser { announce(teaser) }
        }
        .onChange(of: session.offersSilence) { _, isOffered in if isOffered { announce("\(SilenceOffer.question) \(SilenceOffer.text)") } }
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
        let label = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return Button { session.openTalk() } label: {
            label {
                ZStack(alignment: .leading) {
                    // Hält den Platz, sonst rückte alles darüber, wenn der Gegner zieht.
                    teaser(talk.teaser ?? "").opacity(session.isTalkMissed ? 0 : 1)
                    if session.isTalkMissed { teaser(Self.missed).transition(.opacity) }
                }
                .animation(.fade, value: session.isTalkMissed)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted).frame(minHeight: isLarge ? 44 : nil)
            }
            .padding(.vertical, isLarge ? 0 : 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(session.isTalkMissed ? Self.missed : talk.teaser ?? "")
        .accessibilityHint(session.isTalkMissed ? "Zeigt ihn mit der Stellung vor dem Gegnerzug" : "Zeigt den ganzen Hinweis")
        .accessibilityIdentifier("coach-meldung")
        // Die Fläche zum Tippen ragt in den Rand der Blase. Steht das Kreuz bei sehr großer Schrift unter dem Text, teilt es sich die Zeile mit dem Pfeil.
        .padding(.vertical, isLarge ? 0 : -11)
        .padding(.bottom, isLarge && title(talk) == nil ? -44 : 0)
    }

    /// Schließt die Meldung und das ganze Gespräch. Ein eigener Knopf „Weiter“ daneben täte dasselbe.
    private func closeTalk(_ talk: CoachTalk) -> DismissButton {
        let hint = session.opponentPause != nil ? "Dein Gegner zieht dann sofort"
            : talk.looksBack ? "Zurück zur aktuellen Stellung"
            : talk.isOpen && talk.kind == .mistake ? "Dein Zug bleibt, die Partie geht weiter" : ""
        return DismissButton(countdown: session.opponentPause ?? session.missedTalkTime, hint: hint) { session.dismissTalk() }
    }

    private static let missed = "Verpassten Hinweis ansehen"

    private func teaser(_ text: String) -> some View {
        Text(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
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
            if hasButtons(talk) { buttons(talk) }
        }
    }

    private func hasAnswers(_ talk: CoachTalk) -> Bool { hasButtons(talk) || !talk.questions.isEmpty || talk.lockedQuestion != nil }
    private func hasButtons(_ talk: CoachTalk) -> Bool { talk.kind == .mistake || talk.next != nil }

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
        if talk.kind == .mistake {
            Button("Zug zurücknehmen") { session.takeBack() }.buttonStyle(.compact)
                // Am anderen Gerät muss der Gegner zustimmen, dafür braucht es ihn.
                .disabled(session.remote.map { !$0.isConnected || $0.asked != nil } ?? false)
        }
    }

    private func title(_ step: CoachTalk.NextStep) -> String {
        switch step {
        case .idea: "Mehr verraten"
        case .solution: "Zug zeigen"
        }
    }
}

/// Wer jede Meldung ungelesen wegklickt, wird ein einziges Mal gefragt, ob sie stören (`NudgeHabit`).
private struct SilenceOffer: View {
    static let question = "Störe ich beim Spielen?"
    static let text = "Ich kann auch warten, bis du mich fragst. In den Einstellungen kannst du den Live-Coach jederzeit wieder einschalten."

    var accept: () -> Void
    var decline: () -> Void

    /// Das Kreuz steht, wo eben noch das der Meldung war. Wer doppelt tippt, soll die Frage nicht ungesehen schließen, denn sie kommt nie wieder.
    @State private var acceptsTaps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoachBubble(title: Self.question, dismiss: DismissButton(hint: "Der Live-Coach bleibt an", action: decline)) {
                Text(Self.text).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityAction(.escape, decline)
            Button("Live-Coach ausschalten", action: accept).buttonStyle(.compact).onUserSide()
        }
        .geometryGroup()
        .allowsHitTesting(acceptsTaps)
        .task {
            guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            acceptsTaps = true
        }
    }
}
