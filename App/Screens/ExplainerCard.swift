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
            PicturePage(title: title, pictureHeight: typeSize.isAccessibilitySize ? 140 : 208) { picture } content: { rows }
            Button("Verstanden", action: close).buttonStyle(.primary).padding(.horizontal, 16).padding(.vertical, 12)
                // Rollt der Text bei sehr großer Schrift, läuft er über dem Knopf weich aus.
                .background(alignment: .top) {
                    LinearGradient(colors: [.ground.opacity(0), .ground], startPoint: .top, endPoint: .bottom).frame(height: 16).offset(y: -16).allowsHitTesting(false)
                }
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
        case .clock:
            // So klein, dass sie auch auf dem kleinsten iPhone nicht unter das Kreuz reicht.
            ClockPicture().scaleEffect(typeSize.isAccessibilitySize ? 0.56 : 0.72).offset(y: typeSize.isAccessibilitySize ? 8 : 12)
        case .analysis: CurvePicture()
        }
    }

    @ViewBuilder private var rows: some View {
        switch explainer {
        case .board:
            FeatureRow("Dein Gegner hat gezogen", "Dann leuchten zwei Felder. Zieh seine Figur vom einen aufs andere.") { FieldMark() }
            FeatureRow("Zug zurücknehmen", "Tipp auf „Zurücknehmen“ oder stell die Figur zurück, bevor dein Gegner zieht.", symbol: "arrow.uturn.backward")
            FeatureRow("Leg dein Gerät daneben", "Auch auf dem Sperrbildschirm steht, was am Brett zu tun ist.", symbol: "iphone")
        case .clock:
            FeatureRow("Leg es quer", "Dann stehen beide Zeiten groß da. Hochkant ist das Schachbrett zurück.", symbol: "rotate.right")
            // Mit Ausrichtungssperre bliebe der Rat sonst ohne Wirkung.
            FeatureRow("Dreht sich nichts?", "Dann wähl oben rechts im Menü „Große Schachuhr“.", symbol: "lock.rotation")
        case .analysis:
            if let name = model.reviewedPlayer {
                FeatureRow("Die Kurve ist die Gewinnchance", "Steigt sie, lief es gut für \(name). Fällt sie steil ab, war ein Zug von \(name) schwach.", symbol: "chart.xyaxis.line")
            } else {
                FeatureRow("Die Kurve ist deine Gewinnchance", "Steigt sie, lief es gut für dich. Fällt sie steil ab, war dein Zug schwach.", symbol: "chart.xyaxis.line")
            }
            FeatureRow("Punkte zeigen wichtige Züge", "Tipp einen an, um ihn zu sehen. Grün war stark, Rot ein Patzer.", symbol: "hand.tap")
            FeatureRow("Probier andere Züge aus", "Zieh auf dem Brett und sieh, was daraus geworden wäre.", symbol: "arrow.triangle.branch")
        }
    }
}

/// Schwarz hat geantwortet, seine Figur steht noch, und beide Felder leuchten.
private struct BoardReplyPicture: View {
    private static let placement = Placement(fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR") ?? .start

    var body: some View {
        TableBoard(placement: Self.placement, lit: Set(["e7", "e5"].compactMap { Square($0) })).padding(8)
    }
}

/// Der Verlauf einer Partie, die lange gut lief und dann kippte.
private struct CurvePicture: View {
    private static let values: [Double] = [50, 52, 51, 55, 54, 60, 58, 66, 65, 72, 70, 74, 38, 41, 36, 44, 42, 63, 61, 70, 74, 82, 80, 91]

    var body: some View {
        WinCurve(values: Self.values, marks: [(6, .good), (11, .blunder), (16, .good)], ply: 12, thickness: 2.5)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .panel(12)
            .padding(.horizontal, 24)
            .padding(.top, 64)
            .padding(.bottom, 24)
    }
}
