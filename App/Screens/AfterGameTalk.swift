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
        if let resolution { ResolutionSection(advice: resolution.advice, balance: progress.balance(of: record)) }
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
        let next = advice.choice.config
        return "Abgemacht. Dein nächster Gegner: \(next.title)\(next.elo.map { ", Elo \($0)" } ?? "")."
    }

    private func decide(_ isAccepted: Bool) {
        answer = isAccepted
        guard isAccepted else { return }
        // Die Engine bleibt, wie sie in den Einstellungen steht. Für die Revanche gilt die von eben.
        model.settings.opponentChoice.wish = advice.choice.wish
        nextOpponent = advice.choice.config
    }
}

/// Der Vorsatz, mit dem es in die Partie ging, und was daraus wurde.
struct ResolutionSection: View {
    var advice: String
    var balance: ResolutionBalance?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dein Vorsatz").font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Text(advice)
                if let balance {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("So oft ging es daneben, diese Partie rechts").font(.subheadline).foregroundStyle(Color.inkMuted)
                        tiles(balance.counts)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("So oft ging es in den letzten \(balance.counts.count) Partien daneben, diese zuletzt: \(balance.counts.map(String.init).joined(separator: ", "))")
                    Text(balance.text)
                } else {
                    Text("Nach der Auswertung steht hier, wie gut es geklappt hat.").font(.subheadline).foregroundStyle(Color.inkMuted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .panel()
        }
        .animation(.page, value: balance)
    }

    /// Links die älteste, rechts hervorgehoben die Partie von eben. Darunter steht, was ihre Zahl bedeutet.
    /// Grün nur, wenn es geklappt hat, sonst läse man auch einen Rückfall als Erfolg.
    private func tiles(_ counts: [Int]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                let isLast = index == counts.count - 1
                let isKept = isLast && count == 0
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                Text("\(count)")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(isKept ? .white : Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(isKept ? Color.active : Color.ink.opacity(0.09), in: shape)
                    .overlay { if isLast, !isKept { shape.strokeBorder(Color.outline, lineWidth: 2) } }
            }
        }
    }
}
