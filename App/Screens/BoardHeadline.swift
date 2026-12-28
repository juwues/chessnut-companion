import SwiftUI

/// Am echten Brett liegt das iPhone daneben. Hier steht so groß, dass man es im Vorbeischauen liest, was zu tun oder wer dran ist.
/// Nach der Partie trägt sie das Ergebnis, mit und ohne Brett.
struct BoardHeadline: View {
    var title: String
    var detail: String?
    /// Am Brett ist etwas zu tun.
    var isTask: Bool
    /// Der Satz darunter sagt, was gerade leuchtet.
    var isDetailLit = false
    /// Hält Platz für zwei Zeilen frei, damit das Brett darunter nicht bei jedem Zug springt. Kurze Überschriften stehen unten, direkt am Brett.
    var reservesSpace: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44

    var body: some View {
        // Ohne Abstand zwischen Titel und Satz: Die große Zeile bringt selbst genug Luft mit.
        ZStack(alignment: .bottomLeading) {
            if reservesSpace {
                VStack(alignment: .leading, spacing: 0) {
                    line("Bauer\nnach")
                    Text("Zuletzt").font(.body)
                }
                .hidden()
            }
            VStack(alignment: .leading, spacing: 0) {
                line(title)
                    .foregroundStyle(isTask ? Color.led : Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(isTask ? "brettanweisung" : "status")
                if let detail {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(isDetailLit ? Color.led : Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Lange Hinweise werden kleiner statt länger, sonst bliebe dem Brett kein Platz.
    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .lineLimit(2)
            .minimumScaleFactor(0.5)
    }
}
