import ChessDomain
import PlaySession
import SwiftUI

/// Eine Karte, die einmal erklärt, worauf man von selbst nicht käme. Wann welche kommt, steht in `GameSession.explainer`.
struct ExplainerCard: View {
    var explainer: Explainer
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            PicturePage(pictureHeight: typeSize.isAccessibilitySize ? 140 : 208) { picture } content: {
                VStack(alignment: .leading, spacing: 20) {
                    Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    rows
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Button("Verstanden", action: close).buttonStyle(.primary).padding(.horizontal, 16).padding(.bottom, 16)
        }
        .overlay(alignment: .topTrailing) { closeButton }
    }

    private func close() { model.explainer = nil }

    /// Auf dem Filz, der immer dunkel ist.
    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).tinted(in: .circle)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Schließen")
        .environment(\.colorScheme, .dark)
        .padding(12)
    }

    private var title: String {
        switch explainer {
        case .board: "So spielst du am Brett"
        case .clock: "Dein Gerät ist auch Schachuhr"
        case .analysis: "So liest du die Analyse"
        }
    }

    @ViewBuilder private var picture: some View {
        switch explainer {
        case .board: BoardReplyPicture()
        case .clock: ClockPicture()
        case .analysis: CurvePicture()
        }
    }

    @ViewBuilder private var rows: some View {
        switch explainer {
        case .board:
            FeatureRow("Zwei Felder leuchten", "Dein Gegner hat gezogen. Zieh seine Figur vom einen aufs andere Feld.") { FieldMark(isLit: true) }
            FeatureRow("Verzogen?", "Stell die Figur zurück, solange dein Gegner überlegt. Dann gilt der Zug nicht.") { FieldMark(symbol: "arrow.uturn.backward") }
            FeatureRow("Leg dein Gerät daneben", "Auch auf dem Sperrbildschirm steht, was am Brett zu tun ist.") { FieldMark(symbol: "iphone") }
        case .clock:
            FeatureRow("Leg es quer", "Dann siehst du beide Zeiten groß. Grün ist, wer am Zug ist.") { FieldMark(symbol: "rotate.right") }
            FeatureRow("Stell es wieder hochkant", "Dann ist das Schachbrett zurück.") { FieldMark(symbol: "iphone") }
        case .analysis:
            FeatureRow("Die Kurve ist die Gewinnchance", "Steigt sie, lief es gut. Fällt sie steil ab, war ein Zug schwach.") { FieldMark(symbol: "chart.xyaxis.line") }
            FeatureRow("Punkte zeigen wichtige Züge", "Tipp einen an, und das Brett springt dorthin.") { FieldMark(symbol: "hand.tap") }
            FeatureRow("Probier andere Züge aus", "Zieh auf dem Brett und sieh, was daraus geworden wäre.") { FieldMark(symbol: "arrow.triangle.branch") }
        }
    }
}

/// Schwarz hat geantwortet, seine Figur steht noch, und beide Felder leuchten.
private struct BoardReplyPicture: View {
    private static let placement = Placement(fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR") ?? .start

    var body: some View {
        TableBoard(placement: Self.placement, lit: Set(["e7", "e5"].compactMap { Square($0) }))
    }
}

/// Der Verlauf einer Partie, die lange gut lief und dann kippte.
private struct CurvePicture: View {
    private static let values: [Double] = [50, 52, 51, 55, 54, 60, 58, 66, 65, 72, 70, 74, 38, 41, 36, 44, 42, 63, 61, 70, 74, 82, 80, 91]

    var body: some View {
        WinCurve(values: Self.values, marks: [(6, .good), (11, .blunder), (16, .good)], ply: 12, thickness: 2.5)
            .foregroundStyle(Color.ink)
    }
}
