import ChessDomain
import SwiftUI

// Grundbausteine, die auch die Live-Aktivität braucht.

/// Werte aus docs/DESIGN.md.
extension Color {
    static let ground = Color("Ground")
    static let surface = Color("Surface")
    /// Hinter dem Brett, wenn der Text auf einer Karte darunter liegt.
    static let stage = Color("Stage")
    static let ink = Color("Ink")
    static let inkMuted = Color("InkMuted")
    static let inkLocked = Color("InkLocked")
    static let hairline = Color("Hairline")

    static let lightSquare = Color(red: 0xE9 / 255, green: 0xE4 / 255, blue: 0xD4 / 255)
    static let darkSquare = Color(red: 0x7A / 255, green: 0x92 / 255, blue: 0x70 / 255)
    /// Einstufungen, hell und dunkel als Text lesbar.
    static let good = Color("Good")
    static let mistake = Color("Mistake")
    static let blunder = Color("Blunder")

    /// Beschriftung von allem Tippbaren.
    static let action = Color("Action")
    /// Kräftige Linie, wo eine Markierung mindestens 3:1 braucht.
    static let outline = Color("Outline")
    /// Eingeschaltet oder ausgewählt. Weiße Schrift darauf ist lesbar.
    static let active = Color("Active")
    /// Nur für das Zusatzpaket, und nur wo noch etwas gesperrt ist.
    static let extra = Color("Extra")
    /// Worüber sich Geräte verbinden: WLAN, Bluetooth oder Internet. Nie tippbar.
    static let connection = Color("Connection")
}

extension Piece {
    var imageName: String { (side == .white ? "w" : "b") + kind.rawValue.uppercased() }
}

extension View {
    /// Kachel unter Figuren und Zeichen, dem Feld eines Schachbretts nachempfunden: matt wie das Brett, nur etwas kräftiger, damit sie auch klein als Grün zu erkennen ist.
    func boardSquare(_ radius: CGFloat = 12) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0x71 / 255, green: 0x9F / 255, blue: 0x67 / 255), Color(red: 0x4D / 255, green: 0x7D / 255, blue: 0x48 / 255)],
                                     startPoint: .top, endPoint: .bottom))
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
        }
    }
}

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
            .boardSquare(size * 0.28)
            .accessibilityHidden(true)
    }
}

/// Farbe einer Seite neben ihrem Namen.
struct SideDot: View {
    var side: Side

    var body: some View {
        Circle()
            .fill(side == .white ? Color.white : .black)
            .strokeBorder(Color.inkMuted, lineWidth: 1)
            .frame(width: 14, height: 14)
    }
}
