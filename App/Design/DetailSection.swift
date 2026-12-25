import SwiftUI

/// Technische Angaben am Ende eines Bildschirms: Bezeichnung links, Wert rechts.
struct DetailSection<Extra: View>: View {
    var rows: [(title: String, value: String)]
    /// Steht im selben Abschnitt unter den Zeilen.
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details").font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows, id: \.title) { row in
                    if row.title != rows.first?.title { Divider().overlay(Color.hairline) }
                    LabeledContent(row.title) { Text(row.value).foregroundStyle(Color.ink).multilineTextAlignment(.trailing) }
                        .foregroundStyle(Color.inkMuted)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .panel()
            extra
        }
    }
}

extension DetailSection where Extra == EmptyView {
    init(rows: [(title: String, value: String)]) { self.init(rows: rows) { EmptyView() } }
}
