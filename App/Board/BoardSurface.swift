import PlaySession
import SwiftUI

extension EnvironmentValues {
    /// Aussehen aller Bretter, flach und in 3D. An der Wurzel gesetzt, damit keines aus der Reihe fällt.
    @Entry var boardStyle = BoardStyle.green
}

extension BoardStyle {
    var title: String {
        switch self {
        case .green: "Grün"
        case .walnut: "Nussbaum"
        case .slate: "Schiefer"
        case .bogOak: "Mooreiche"
        }
    }

    /// Spielfläche und Rahmen aus echtem Material, aus `scripts/board-styles.py`. Das grüne Brett ist einfarbig.
    fileprivate var texture: Image? {
        switch self {
        case .green: nil
        case .walnut: Image(.boardWalnut)
        case .slate: Image(.boardSlate)
        case .bogOak: Image(.boardBogOak)
        }
    }

    var frameTexture: Image? {
        switch self {
        case .green: nil
        case .walnut: Image(.frameWalnut)
        case .slate: Image(.frameSlate)
        case .bogOak: Image(.frameBogOak)
        }
    }

    /// Dasselbe Brett auf dem Tisch, aus `scripts/table-board.py`.
    var table: Image {
        switch self {
        case .green: Image(.tableBoard)
        case .walnut: Image(.tableBoardWalnut)
        case .slate: Image(.tableBoardSlate)
        case .bogOak: Image(.tableBoardBogOak)
        }
    }

    /// Aufgehellt sähe ein dunkles Feld aus Schiefer aus wie ein helles, auf dem grünen Brett fiele Grün nicht auf.
    var selection: Color { self == .green ? .white.opacity(0.45) : .active.opacity(0.55) }

    /// Koordinaten im Rahmen.
    var label: Color {
        switch self {
        case .green, .walnut: Color(red: 0.95, green: 0.88, blue: 0.74)
        case .slate: Color(red: 0.88, green: 0.92, blue: 0.95)
        case .bogOak: Color(red: 0.90, green: 0.87, blue: 0.82)
        }
    }
}

/// Die 64 Felder ohne alles, was darauf liegt.
struct BoardSurface: View {
    @Environment(\.boardStyle) private var style

    var body: some View {
        if let texture = style.texture {
            // Um ein Vielfaches verkleinert flimmerte die Maserung sonst.
            texture.resizable().interpolation(.high)
        } else {
            Canvas { context, size in
                let cell = size.width / 8
                for square in 0..<64 {
                    let rect = CGRect(x: CGFloat(square % 8) * cell, y: CGFloat(square / 8) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color((square % 8 + square / 8).isMultiple(of: 2) ? .lightSquare : .darkSquare))
                }
            }
        }
    }
}
