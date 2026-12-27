import SwiftUI

/// Technische Angaben am Ende eines Bildschirms: Bezeichnung links, Wert rechts.
struct DetailSection: View {
    var rows: [(title: String, value: String)]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details").font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows, id: \.title) { row in
                    if row.title != rows.first?.title { Divider().overlay(Color.hairline) }
                    Group {
                        // Bei sehr großer Schrift bräche der Wert in einer schmalen Spalte Wort für Wort um.
                        if typeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.title)
                                Text(row.value).foregroundStyle(Color.ink)
                            }
                            .accessibilityElement(children: .combine)
                        } else {
                            LabeledContent(row.title) { Text(row.value).foregroundStyle(Color.ink).multilineTextAlignment(.trailing) }
                        }
                    }
                    .foregroundStyle(Color.inkMuted)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .panel()
        }
    }
}
