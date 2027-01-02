import ChessDomain
import SwiftUI

extension View {
    /// Fragt nach der Figur, wenn ein Bauer die letzte Reihe erreicht. `moves`: alle Umwandlungen dieses einen Bauernzugs, leer ohne Frage.
    /// `far`: die Seite, die gegenüber sitzt und die Auswahl von dort liest.
    func promotionSheet(_ moves: Binding<[ChessMove]>, far: Side? = nil, choose: @escaping (ChessMove) -> Void) -> some View {
        sheet(isPresented: Binding { !moves.wrappedValue.isEmpty } set: { if !$0 { moves.wrappedValue = [] } }) {
            PromotionPicker(moves: moves.wrappedValue, far: far) { move in
                moves.wrappedValue = []
                Task {
                    // Erst gibt das Fenster das Brett frei, dann zieht der Bauer.
                    try? await Task.sleep(for: .milliseconds(250))
                    choose(move)
                }
            }
        }
    }
}

private struct PromotionPicker: View {
    /// Beim Schließen ist die Auswahl schon leer, die Figuren sollen aber noch mit hinausgleiten.
    @State var moves: [ChessMove]
    var far: Side?
    var choose: (ChessMove) -> Void

    var body: some View {
        let side: Side = moves.first?.to.rank == 0 ? .black : .white
        HStack(spacing: 8) {
            ForEach(PieceKind.promotions, id: \.self) { kind in
                if let move = moves.first(where: { $0.promotion == kind }) {
                    Button { choose(move) } label: {
                        Image(Piece(side, kind).imageName)
                            .resizable().scaledToFit().padding(8)
                            .background(Color.darkSquare, in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(kind.germanName)
                }
            }
        }
        .rotationEffect(.degrees(side == far ? 180 : 0))
        .padding(16)
        .presentationDetents([.height(130)])
        // Im Querformat füllte iOS damit sonst den ganzen Bildschirm.
        .presentationCompactAdaptation(.none)
        .presentationBackground(Color.surface)
    }
}
