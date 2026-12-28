import ChessDomain
import Coach
import Analysis
import SwiftUI

/// Werte aus docs/DESIGN.md.
extension Color {
    static let ground = Color("Ground")
    static let surface = Color("Surface")
    /// Hinter dem Brett, wenn der Text auf einer Karte darunter liegt.
    static let stage = Color("Stage")
    static let ink = Color("Ink")
    static let inkMuted = Color("InkMuted")
    static let led = Color("Led")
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
}

extension ShapeStyle where Self == LinearGradient {
    /// Spieltisch hinter den Bildern der Einführung. Wie das Brett hell und dunkel gleich.
    static var felt: LinearGradient {
        LinearGradient(colors: [Color(red: 0x2E / 255, green: 0x46 / 255, blue: 0x34 / 255), Color(red: 0x3A / 255, green: 0x58 / 255, blue: 0x41 / 255)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension Animation {
    /// Alles, was zu einem Seitenwechsel gehört, bewegt sich mit dieser einen Kurve und wirkt so als eine Einheit.
    static let page = Animation.smooth(duration: 0.35)
    /// Nur für `TurningBoard`, das seine Kurven selbst mitbringt. Länger, weil sich ein ganzes Brett dreht.
    static let turn = Animation.linear(duration: 0.65)
}

extension AnyTransition {
    /// Die neue Seite blendet deckend über der alten ein, die erst danach verschwindet. Sonst wäre auf halbem Weg alles
    /// durchsichtig, auch was auf beiden Seiten gleich ist. Braucht einen Grund, `compositingGroup()` und die höhere Ebene.
    @MainActor static let page = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeIn(duration: 0.15).delay(0.2)))
    /// Für Inhalt ohne eigenen Grund an derselben Stelle, etwa zwei Texte: Erst geht der alte, dann kommt der neue.
    @MainActor static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.15)),
                                                          removal: .opacity.animation(.easeIn(duration: 0.12)))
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

/// Die eine Hauptaktion eines Bildschirms: gewölbter Balken, links die Figur, rechts das Zeichen dafür, was passiert.
/// Das Dreieck nur, wo etwas beginnt.
struct MainBar: View {
    var piece: Piece?
    var title: String
    var subtitle: String?
    var symbol = "play.fill"
    var action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                // Bei sehr großer Schrift zählt die Breite für die Wörter.
                if let piece, !typeSize.isAccessibilitySize { PieceTile(piece: piece, size: 46) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.subheadline).opacity(isEnabled ? 0.75 : 1) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background((isEnabled ? Color.ground : .inkMuted).opacity(0.14), in: .circle)
            }
            .padding(9)
            .padding(.leading, piece == nil || typeSize.isAccessibilitySize ? 12 : 0)
            .foregroundStyle(isEnabled ? Color.ground : .inkMuted)
            .background {
                // Gesperrt flach statt durchscheinend: Der Balken schwebt über dem Inhalt, und seine Unterzeile sagt, was noch fehlt.
                if isEnabled {
                    Color.clear.raised(.main, in: shape)
                } else {
                    shape.fill(Color.surface).strokeBorder(Color.hairline, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Gewölbte Oberfläche: Verlauf von oben nach unten, Lichtkante, weicher Schatten.
enum RaisedMaterial {
    /// Hauptaktion: dunkel auf hellem, cremefarben auf dunklem Grund.
    case main
    /// Eingeschaltet oder ausgewählt.
    case active

    fileprivate var colors: [Color] {
        switch self {
        case .main: [Color("MainTop"), Color("MainBottom")]
        case .active: [Color(red: 0x4F / 255, green: 0x84 / 255, blue: 0x47 / 255), Color(red: 0x3F / 255, green: 0x70 / 255, blue: 0x37 / 255)]
        }
    }

    fileprivate var shadow: (opacity: Double, radius: CGFloat, y: CGFloat) {
        switch self {
        case .main: (0.22, 5, 3)
        case .active: (0.22, 2, 1)
        }
    }
}

extension View {
    func raised(_ material: RaisedMaterial, in shape: some InsettableShape) -> some View {
        background {
            shape
                .fill(LinearGradient(colors: material.colors, startPoint: .top, endPoint: .bottom))
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.04), .black.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .shadow(color: .black.opacity(material.shadow.opacity), radius: material.shadow.radius, y: material.shadow.y)
        }
        .contentShape(shape)
    }

    /// Fläche für Inhalte: flach, wie die Abschnitte in den Einstellungen. Tiefe bleibt der Hauptaktion und dem Coach.
    func panel(_ radius: CGFloat = 22) -> some View {
        background(Color.surface, in: .rect(cornerRadius: radius, style: .continuous))
    }

    /// Leiste am unteren Rand, in `safeAreaBar`: durchsichtig wie die Kopfleiste. Die Unschärfe darunter kommt von `.screen()`.
    func bottomBar() -> some View { environment(\.isInBar, true) }

    /// Feld eines Schachbretts als Unterlage für Figuren.
    func boardSquare(_ radius: CGFloat = 12) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0x8B / 255, green: 0xA4 / 255, blue: 0x80 / 255), Color(red: 0x6F / 255, green: 0x87 / 255, blue: 0x65 / 255)],
                                     startPoint: .top, endPoint: .bottom))
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
        }
    }

    func screen() -> some View {
        background(Color.ground.ignoresSafeArea())
            .foregroundStyle(Color.ink)
            // Kopf- und Fußleiste bleiben durchsichtig, der Inhalt läuft darunter weich aus.
            .scrollEdgeEffectStyle(.soft, for: .vertical)
    }
}

extension EnvironmentValues {
    /// Unter dem Knopf läuft Inhalt durch.
    @Entry var isInBar = false
}

extension Shape {
    /// Fläche mit feiner Kante und weichem Schatten, nur für die Sprechblase.
    func softSurface() -> some View {
        fill(Color.surface)
            .stroke(Color.hairline, lineWidth: 1)
            .shadow(color: .black.opacity(0.07), radius: 8, y: 4)
    }
}
