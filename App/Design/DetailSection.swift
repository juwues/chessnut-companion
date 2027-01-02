import SwiftUI

/// Technische Angaben am Ende eines Bildschirms: Bezeichnung links, Wert rechts.
struct DetailSection: View {
    var title: String
    var rows: [(title: String, value: String)]
    /// Zeilen, die beim Antippen mehr erklären, nach ihrem Titel.
    var explanations: [String: () -> Void] = [:]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width = CGFloat.infinity

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows, id: \.title) { row in
                    if row.title != rows.first?.title { Divider().overlay(Color.hairline) }
                    if let explain = explanations[row.title] {
                        Button(action: explain) { line(row, isExplained: true) }
                            .buttonStyle(PressStyle())
                            .accessibilityHint("Öffnet eine kurze Erklärung")
                    } else {
                        line(row)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .panel()
        }
    }

    private func line(_ row: (title: String, value: String), isExplained: Bool = false) -> some View {
        Group {
            // Bei sehr großer Schrift bräche der Wert in einer schmalen Spalte Wort für Wort um.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    // Neben dem Wert nähme das Zeichen ihm die Breite, die lange Wörter hier brauchen.
                    HStack(spacing: 6) {
                        Text(row.title)
                        if isExplained { infoSign }
                    }
                    Text(row.value).foregroundStyle(isExplained ? Color.action : .ink)
                }
                .accessibilityElement(children: .combine)
            } else {
                LabeledContent(row.title) {
                    HStack(spacing: 6) {
                        Text(row.value).multilineTextAlignment(.trailing)
                        if isExplained { infoSign }
                    }
                    .foregroundStyle(isExplained ? Color.action : .ink)
                    // Sonst reichte ein langer Wert bis an die Bezeichnung heran.
                    .frame(maxWidth: width * 2 / 3, alignment: .trailing)
                }
            }
        }
        .foregroundStyle(Color.inkMuted)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var infoSign: some View {
        Image(systemName: "info.circle").font(.footnote.weight(.semibold)).foregroundStyle(Color.action).accessibilityHidden(true)
    }
}
