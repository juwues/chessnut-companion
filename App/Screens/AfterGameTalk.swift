import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Was der Coach gleich nach der Partie über mehrere Partien hinweg zu sagen hat. Oft ist das nichts.
struct AfterGameTalk: View {
    /// Kennung der letzten Sprechblase, damit die Seite dorthin rollen kann.
    static let reply = "antwort"

    var record: GameRecord
    var progress: PlayerProgress
    @Binding var nextOpponent: OpponentConfig?
    @Binding var replyHeight: CGFloat

    var hasContent: Bool { strength != nil || resolution != nil }

    private var strength: StrengthAdvice? { progress.strengthAdvice(after: record) }
    private var resolution: Resolution? { record.countsForProgress ? progress.resolution(before: record) : nil }

    var body: some View {
        if let strength { StrengthQuestion(advice: strength, nextOpponent: $nextOpponent, replyHeight: $replyHeight) }
        if let resolution { ResolutionBubble(advice: resolution.advice, balance: progress.balance(of: record)) }
    }
}

/// Der Coach fragt, der Nutzer entscheidet. Ohne Antwort bleibt alles, wie es ist.
struct StrengthQuestion: View {
    var advice: StrengthAdvice
    @Binding var nextOpponent: OpponentConfig?
    @Binding var replyHeight: CGFloat

    @Environment(AppModel.self) private var model
    @State private var answer: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoachBubble(mood: advice.isStronger ? .pleased : .calm) { CoachParagraphs(advice.text) }
            if let answer {
                UserBubble(text: answer ? yes : no)
                CoachBubble { CoachParagraphs(answer ? agreed : "Gut, dann bleibt es dabei.") }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { replyHeight = $0 }
                    .id(AfterGameTalk.reply)
                    .transition(.opacity)
            } else {
                AnswerButtons(alignment: .trailing) {
                    Button(no) { decide(false) }
                    Button(yes) { decide(true) }
                }
                .onUserSide()
            }
        }
        .animation(.page, value: answer)
    }

    private var yes: String { advice.isStronger ? "Ja, etwas schwerer" : "Ja, etwas leichter" }
    private let no = "So lassen"

    private var agreed: String {
        "Abgemacht. Der Computer spielt jetzt auf dieser Stufe: \(advice.choice.config.strength)."
    }

    private func decide(_ isAccepted: Bool) {
        answer = isAccepted
        guard isAccepted else { return }
        // Die Engine bleibt, wie sie in den Einstellungen steht. Für die Revanche gilt die von eben.
        model.settings.opponentChoice.wish = advice.choice.wish
        nextOpponent = advice.choice.config
    }
}

/// Der Vorsatz, mit dem es in die Partie ging, und was daraus wurde. Vor der Partie erinnert der Coach in derselben Form daran.
struct ResolutionBubble: View {
    var advice: String
    var balance: ResolutionBalance?

    var body: some View {
        CoachBubble(mood: balance?.isKept == true ? .pleased : .calm, title: "Dein Vorsatz") {
            Text(advice).fixedSize(horizontal: false, vertical: true)
            Text(balance?.text ?? "Nach der Auswertung sage ich dir, wie gut es geklappt hat.")
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(.page, value: balance)
    }
}
