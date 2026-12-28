import SwiftUI

/// Technische Angaben am Ende eines Bildschirms: Bezeichnung links, Wert rechts.
struct DetailSection: View {
    var rows: [(title: String, value: String)]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width = CGFloat.infinity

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
                            LabeledContent(row.title) {
                                Text(row.value).foregroundStyle(Color.ink).multilineTextAlignment(.trailing)
                                    // Sonst reichte ein langer Wert bis an die Bezeichnung heran.
                                    .frame(maxWidth: width * 2 / 3, alignment: .trailing)
                            }
                        }
                    }
                    .foregroundStyle(Color.inkMuted)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .panel()
        }
    }
}
