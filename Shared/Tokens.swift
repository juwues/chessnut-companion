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

    /// Tippbare Schrift ohne eigene Fläche.
    static let action = Color("Action")
    /// Fläche der Nebenaktionen: Elfenbein, im Dunkeln nur ein Hauch davon. Die Schrift darauf ist `ink`.
    static let quiet = Color("Quiet")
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

/// Grund einer Kachel. Weiße Figuren und Zeichen stehen auf dunklem, schwarze auf hellem.
enum TileGround {
    case walnut, ivory
    /// In der Hauptaktion, wo Nussbaum zu schwer wäre.
    case green

    fileprivate var colors: [Color] {
        switch self {
        case .walnut: [Color(red: 0x5B / 255, green: 0x4A / 255, blue: 0x3D / 255), Color(red: 0x39 / 255, green: 0x2C / 255, blue: 0x23 / 255)]
        case .ivory: [Color(red: 0xF3 / 255, green: 0xED / 255, blue: 0xDE / 255), Color(red: 0xDD / 255, green: 0xD5 / 255, blue: 0xC0 / 255)]
        case .green: [Color(red: 0x55 / 255, green: 0x94 / 255, blue: 0x7A / 255), Color(red: 0x35 / 255, green: 0x6F / 255, blue: 0x53 / 255)]
        }
    }

    /// Licht auf der oberen Kante. Auf Elfenbein sähe man es nicht, dort zeichnet unten ein Hauch Holz den Rand.
    fileprivate var edge: LinearGradient {
        self == .ivory ? LinearGradient(colors: [.white.opacity(0.9), Color(red: 0x5C / 255, green: 0x40 / 255, blue: 0x2B / 255).opacity(0.3)], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center)
    }
}

extension View {
    /// Kachel unter einer Figur oder einem Zeichen.
    func tile(_ ground: TileGround, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(LinearGradient(colors: ground.colors, startPoint: .top, endPoint: .bottom))
            .clipShape(shape)
            .overlay { shape.strokeBorder(ground.edge, lineWidth: 1) }
    }
}

/// Figur wie auf dem Brett der Startseite. Sie steht für jemanden oder für den Beginn von etwas: Gegner, Seite, neue Partie.
/// Wo es um die Stellung geht, `FieldPiece`. Die Bilder kommen aus `scripts/table-board.py --tiles`, der Schatten läuft bis an den Rand.
struct PieceTile: View {
    var piece: Piece
    var size: CGFloat = 36
    /// Steht in der Hauptaktion.
    var isOnMain = false

    var body: some View {
        Image("tile-" + piece.imageName)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .tile(piece.side == .black ? .ivory : isOnMain ? .green : .walnut, radius: size * 0.28)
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
