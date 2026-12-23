import ChessDomain
import SwiftUI

/// Figur auf einem Brettfeld, wie sie auch in Hauptaktion und Farbwahl erscheint.
struct PieceTile: View {
    var piece: Piece
    var size: CGFloat = 36

    var body: some View {
        Image(piece.imageName)
            .resizable()
            .scaledToFit()
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(Color.darkSquare, in: .rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// Ein Zug zum Verstehen: Figurenbild und Klartext, das Kürzel leise darunter.
struct MoveLabel: View {
    var wording: MoveWording
    /// Steht vor dem Kürzel, zum Beispiel „Zug 14“.
    var detail: String?

    init(_ wording: MoveWording, detail: String? = nil) {
        self.wording = wording
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: -8) {
                PieceTile(piece: wording.piece)
                if let captured = wording.captured {
                    PieceTile(piece: Piece(wording.piece.side.opposite, captured), size: 28)
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.ground, lineWidth: 2) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(wording.text + ending).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Text([detail, wording.notation].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.inkMuted)
                    // Vorgelesen hilft das Kürzel niemandem.
                    .accessibilityLabel(detail ?? "")
                    .accessibilityHidden(detail == nil)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var ending: String { wording.isCheckmate ? ", Schachmatt" : wording.isCheck ? ", Schach" : "" }
}
