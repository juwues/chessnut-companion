import ChessDomain
import SwiftUI

/// Ein Zug zum Verstehen: Klartext, das Kürzel leise darunter. Ohne Figurenbild, denn die Wörter nennen die Figuren schon.
struct MoveLabel: View {
    var wording: MoveWording
    /// Steht vor dem Kürzel, zum Beispiel „Zug 14“.
    var detail: String?

    init(_ wording: MoveWording, detail: String? = nil) {
        self.wording = wording
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                // Ohne das feste Leerzeichen.
                .accessibilityLabel(wording.text + ending)
            Text([detail, wording.notation].compactMap { $0 }.joined(separator: ", "))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Color.inkMuted)
                // Vorgelesen hilft das Kürzel niemandem.
                .accessibilityLabel(detail ?? "")
                .accessibilityHidden(detail == nil)
        }
        .accessibilityElement(children: .combine)
    }

    /// Das Feld steht nie allein in der zweiten Zeile: „auf f3“ bleibt zusammen.
    private var title: String {
        guard let space = wording.text.lastIndex(of: " ") else { return wording.text + ending }
        return wording.text.replacingCharacters(in: space...space, with: "\u{00A0}") + ending
    }

    private var ending: String { wording.isCheckmate ? ", Schachmatt" : wording.isCheck ? ", Schach" : "" }
}

/// Figur wie auf dem flachen Brett, auf einem seiner Felder: Schwarz auf hellem, Weiß auf dunklem, so sind beide überall klar zu erkennen.
/// Steht nur, wo sie ein Wort ersetzt. Für Gegner, Seite oder den Beginn einer Partie `PieceTile`.
struct FieldPiece: View {
    var piece: Piece
    var size: CGFloat

    var body: some View {
        Image(piece.imageName)
            .resizable()
            .frame(width: size, height: size)
            .background(Self.field(under: piece.side), in: .rect(cornerRadius: size * 0.2, style: .continuous))
            .accessibilityHidden(true)
    }

    static func field(under side: Side) -> Color { side == .white ? .darkSquare : .lightSquare }
}
