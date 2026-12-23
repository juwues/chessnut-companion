import ChessDomain
import Coach
import Analysis
import SwiftUI

/// Werte aus docs/DESIGN.md.
extension Color {
    static let ground = Color("Ground")
    static let surface = Color("Surface")
    static let ink = Color("Ink")
    static let inkMuted = Color("InkMuted")
    static let led = Color("Led")
    static let hairline = Color("Hairline")

    static let lightSquare = Color(red: 0xE9 / 255, green: 0xE4 / 255, blue: 0xD4 / 255)
    static let darkSquare = Color(red: 0x7A / 255, green: 0x92 / 255, blue: 0x70 / 255)
    static let good = Color(red: 0x8D / 255, green: 0xB5 / 255, blue: 0x80 / 255)
    static let mistake = Color(red: 0xE0 / 255, green: 0xA2 / 255, blue: 0x4C / 255)
    static let blunder = Color(red: 0xD9 / 255, green: 0x63 / 255, blue: 0x4F / 255)
}

extension Piece {
    var imageName: String { (side == .white ? "w" : "b") + kind.rawValue.uppercased() }
}

extension MoveJudgement {
    var color: Color? {
        switch self {
        case .best, .good: nil
        case .inaccuracy: .inkMuted
        case .mistake: .mistake
        case .blunder: .blunder
        }
    }

    var title: String {
        switch self {
        case .best: "Bester Zug"
        case .good: "Guter Zug"
        case .inaccuracy: "Ungenau"
        case .mistake: "Fehler"
        case .blunder: "Patzer"
        }
    }

    /// Übliche Schachzeichen, damit die Einstufung nicht nur an der Farbe hängt.
    var glyph: String {
        switch self {
        case .best, .good: ""
        case .inaccuracy: "?!"
        case .mistake: "?"
        case .blunder: "??"
        }
    }
}

/// Die eine Hauptaktion eines Bildschirms: heller Balken, links die Figur, rechts das Startfeld.
struct MainBar: View {
    var piece: Piece?
    var title: String
    var subtitle: String?
    var symbol = "play.fill"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let piece {
                    Image(piece.imageName)
                        .resizable().scaledToFit()
                        .padding(4)
                        .frame(width: 44, height: 44)
                        .background(Color.darkSquare, in: .rect(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.subheadline).opacity(0.65) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 44, height: 44)
                    .background(Color.ground, in: .rect(cornerRadius: 8))
            }
            .padding(8)
            .padding(.leading, piece == nil ? 8 : 0)
            .foregroundStyle(Color.ground)
            .background(Color.ink, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func panel(_ radius: CGFloat = 14) -> some View { background(Color.surface, in: .rect(cornerRadius: radius)) }

    func screen() -> some View {
        background(Color.ground.ignoresSafeArea())
            .foregroundStyle(Color.ink)
            .toolbarBackground(Color.ground, for: .navigationBar)
    }
}
