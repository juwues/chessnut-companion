import ChessDomain
import SwiftUI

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
            HStack(alignment: .top, spacing: -Self.overlap) {
                PieceTile(piece: wording.piece, size: Self.tile).zIndex(1)
                if let captured = wording.captured {
                    PieceTile(piece: Piece(wording.piece.side.opposite, captured), size: 28)
                        .mask { besideTheCapturer }
                        .padding(.top, Self.drop)
                }
            }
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
        }
        .accessibilityElement(children: .combine)
    }

    private static let tile: CGFloat = 36
    /// Versetzt und nur an der Ecke verdeckt bleiben es erkennbar zwei Felder.
    private static let overlap: CGFloat = 2
    private static let drop: CGFloat = 16
    private static let gap: CGFloat = 2

    /// Der Spalt zur schlagenden Figur ist ausgeschnitten statt übermalt, so passt er auf jeden Grund.
    private var besideTheCapturer: some View {
        Rectangle()
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Self.tile * 0.28 + Self.gap, style: .continuous)
                    .frame(width: Self.tile + 2 * Self.gap, height: Self.tile + 2 * Self.gap)
                    .offset(x: Self.overlap - Self.tile - Self.gap, y: -Self.drop - Self.gap)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
    }

    /// Das Feld steht nie allein in der zweiten Zeile: „auf f3“ bleibt zusammen.
    private var title: String {
        guard let space = wording.text.lastIndex(of: " ") else { return wording.text + ending }
        return wording.text.replacingCharacters(in: space...space, with: "\u{00A0}") + ending
    }

    private var ending: String { wording.isCheckmate ? ", Schachmatt" : wording.isCheck ? ", Schach" : "" }
}
