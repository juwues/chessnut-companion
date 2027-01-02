import SwiftUI

/// Am echten Brett liegt das iPhone daneben. Hier steht so groß, dass man es im Vorbeischauen liest, was zu tun oder wer dran ist.
/// Nach der Partie trägt sie das Ergebnis, mit und ohne Brett.
struct BoardHeadline: View {
    var title: String
    var detail: String?
    /// Am Brett ist etwas zu tun.
    var isTask: Bool
    /// Hält Platz für zwei Zeilen frei, damit das Brett darunter nicht bei jedem Zug springt. Kurze Überschriften stehen unten, direkt am Brett.
    var reservesSpace: Bool
    /// An diesem Gerät hat jemand gewonnen, der Coach freut sich mit.
    var isWin = false
    /// Quer steht sie neben dem Brett statt darüber. Dort beginnt sie oben, und der Platz reicht für größere Schrift.
    var isBeside = false

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 36

    var body: some View {
        // Ohne Abstand zwischen Titel und Satz: Die große Zeile bringt selbst genug Luft mit.
        ZStack(alignment: isBeside ? .topLeading : .bottomLeading) {
            if reservesSpace {
                VStack(alignment: .leading, spacing: 0) {
                    line("Bauer\nnach")
                    Text("Zuletzt").font(.title3)
                }
                .hidden()
            }
            HStack(spacing: 12) {
                texts
                if isWin {
                    Spacer(minLength: 0)
                    CoachFigure(size: 64, mood: .pleased).transition(.rearranged)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 0) {
            line(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(isTask ? "brettanweisung" : "status")
                .swaps(with: title)
            Text(detail ?? "")
                .font(.title3)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .swaps(with: detail)
        }
    }

    /// Lange Hinweise werden kleiner statt länger, sonst bliebe dem Brett kein Platz.
    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: isBeside ? size * 1.25 : size, weight: .bold))
            .lineLimit(2)
            .minimumScaleFactor(0.5)
    }
}
