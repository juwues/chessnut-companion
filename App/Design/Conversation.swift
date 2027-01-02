import Coach
import SwiftUI

// Gespräch mit dem Coach: Er spricht links mit Figur und Blase, der Nutzer antwortet rechts.

/// Das Gesicht von Jess als Zeichen, ohne Regung. Auf Knöpfen und in Zeilen, die zu Jess führen.
struct JessMark: View {
    var size: CGFloat = 28

    var body: some View { CoachPortrait(shot: .rest(.calm), size: size).accessibilityHidden(true) }
}

/// Beschriftung eines Knopfs, der ein Gespräch mit Jess öffnet. Im Gespräch selbst nicht, dort steht Jess schon daneben.
struct JessLabel: View {
    var title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 8) {
            JessMark()
            Text(title)
        }
    }
}

/// Was Jess zu dem sagt, was gerade zu sehen ist. Antippen öffnet das Gespräch dazu.
struct JessRow: View {
    var text: String
    /// `nil`, wenn es darüber hinaus nichts zu fragen gibt. Dann steht der Satz ohne Fläche da, sonst lüde er zum Antippen ein.
    var action: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let action {
            Button(action: action) { content.tinted(in: .rect(cornerRadius: 16, style: .continuous)) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Coach fragen")
                .accessibilityValue(text)
        } else {
            content.accessibilityElement(children: .ignore).accessibilityLabel("Coach: \(text)")
        }
    }

    private var content: some View {
        // Bei sehr großer Schrift braucht der Text die ganze Breite.
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack {
                JessMark(size: 44)
                if isLarge { Spacer(minLength: 0); chevron }
            }
            ZStack(alignment: .leading) {
                // Immer Platz für drei Zeilen, sonst rückte beim Blättern alles darunter mit der Länge des Satzes.
                if !isLarge { Text(verbatim: " \n \n ").hidden() }
                Text(text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(isLarge ? nil : 3)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: isLarge)
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isLarge { chevron }
        }
        .padding(8)
        .frame(minHeight: 64)
    }

    @ViewBuilder private var chevron: some View {
        if action != nil {
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted).padding(.trailing, 4).accessibilityHidden(true)
        }
    }
}

/// Coach-Text in kurzen Absätzen.
struct CoachParagraphs: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
/// Sie beginnt rechts wie alles, was der Nutzer sagt: Die erste Frage steht dort ganz, die nächste kommt links angeschnitten hervor.
/// Liegt auf einem Rand von 16 und reicht darüber hinaus bis an die Kante.
struct SuggestedQuestions<Question: Hashable, Pill: View>: View {
    /// Die wichtigste zuerst.
    var questions: [Question]
    @ViewBuilder var pill: (Question) -> Pill
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Hier ist eine Frage allein breiter als der Bildschirm. Untereinander darf sie umbrechen.
            VStack(alignment: .trailing, spacing: 8) { ForEach(questions, id: \.self, content: pill) }.padding(.leading, 48).onUserSide()
        } else {
            ViewThatFits(in: .horizontal) {
                // Was ohne Rollen passt, steht auf der Seite des Nutzers. Ein Scrollbereich rechnete dabei den Rand nicht mit.
                row.onUserSide()
                ScrollView(.horizontal) { row }
                    .defaultScrollAnchor(.trailing)
                    .scrollIndicators(.hidden)
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .padding(.horizontal, -16)
            }
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            ForEach(Array(questions.enumerated().reversed()), id: \.element) { index, question in
                // Vorgelesen wird trotzdem die wichtigste zuerst.
                pill(question).accessibilitySortPriority(Double(-index))
            }
        }
        .accessibilityElement(children: .contain)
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
    /// Gehört zum Zusatzpaket und ist noch gesperrt. Antippen zeigt das Angebot.
    var isLocked = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if isLocked { Image(systemName: "lock.fill").imageScale(.small) }
                Text(text).multilineTextAlignment(.leading)
            }
                .foregroundStyle(isLocked ? Color.extra : .ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                // Zuletzt, sonst schrumpfte der Rahmen in einer langen Karte auf die Mindesthöhe.
                .fixedSize(horizontal: false, vertical: true)
                .background(isLocked ? Color.extra.opacity(0.14) : .quiet, in: .rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(isLocked ? "\(text), gesperrt" : text)
        .accessibilityHint(isLocked ? "Zeigt das Zusatzpaket" : "")
    }
}

extension View {
    /// Antwortmöglichkeiten des Nutzers stehen auf seiner Seite.
    func onUserSide() -> some View { frame(maxWidth: .infinity, alignment: .trailing) }
}
