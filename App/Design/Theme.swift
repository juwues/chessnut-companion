import ChessDomain
import Coach
import Analysis
import SwiftUI

extension ShapeStyle where Self == LinearGradient {
    /// Spieltisch im Film einer Partie. Wie das Brett hell und dunkel gleich.
    static var felt: LinearGradient {
        LinearGradient(colors: [Color(red: 0x2E / 255, green: 0x46 / 255, blue: 0x34 / 255), Color(red: 0x3A / 255, green: 0x58 / 255, blue: 0x41 / 255)],
                       startPoint: .top, endPoint: .bottom)
    }
}

extension Animation {
    /// Alles, was zu einem Seitenwechsel gehört, bewegt sich mit dieser einen Kurve und wirkt so als eine Einheit.
    static let page = Animation.smooth(duration: 0.35)
    /// Auf einem Bildschirm rückt alles zusammen an einen neuen Platz. Gehört zu `AnyTransition.rearranged`: Das Alte ist dann fast fort.
    static let rearrange = Animation.smooth(duration: 0.35).delay(0.08)
    /// Etwas Kleines kommt oder geht, ohne dass sich sonst etwas bewegt.
    static let fade = Animation.easeOut(duration: 0.15)
    /// Das flache Brett dreht sich zur anderen Seite.
    static let turnOver = Animation.smooth(duration: 0.6)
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
    /// Wie `swap`, wenn sich mit `Animation.rearrange` ringsum alles verschiebt. Das Neue kommt erst, wenn sein Platz fertig ist, sonst ragte es kurz darüber hinaus.
    @MainActor static let rearranged = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.32)),
                                                                removal: .opacity.animation(.easeIn(duration: 0.12)))
}

extension Color {
    /// Schrift eines gesperrten Knopfs: dieselbe Farbe, fast bis zur leisen Schrift gedämpft und noch gut zu lesen.
    var locked: Color { mix(with: .inkMuted, by: 0.7) }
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
    @Environment(\.waiting) private var waiting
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
                Group {
                    if waiting != nil { WaitingIndicator() } else { Image(systemName: symbol).font(.system(size: 17, weight: .bold)) }
                }
                .frame(width: 44, height: 44)
                .background(.foreground.opacity(0.14), in: .circle)
            }
            .padding(9)
            .padding(.leading, piece == nil || typeSize.isAccessibilitySize ? 12 : 0)
            .mainSurface(in: shape, isEnabled: isEnabled)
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
    /// Hauptaktion zum Zusatzpaket, in dessen Lila.
    case extra

    fileprivate var colors: [Color] {
        switch self {
        case .main: [Color("MainTop"), Color("MainBottom")]
        case .active: [Color(red: 0x4F / 255, green: 0x84 / 255, blue: 0x47 / 255), Color(red: 0x3F / 255, green: 0x70 / 255, blue: 0x37 / 255)]
        // Unten kräftiger statt schwärzer, sonst wird das helle Lila im Dunkeln grau.
        case .extra: [Color.extra.mix(with: .white, by: 0.08), Color.extra.mix(with: Color(red: 0x4A / 255, green: 0x10 / 255, blue: 0x90 / 255), by: 0.22)]
        }
    }

    /// Schrift auf dem Abdruck der gesperrten Hauptaktion.
    fileprivate var lockedText: Color { colors[1].locked }

    fileprivate var shadow: (opacity: Double, radius: CGFloat, y: CGFloat) {
        switch self {
        case .main, .extra: (0.22, 5, 3)
        case .active: (0.22, 2, 1)
        }
    }
}

extension View {
    /// Für einen Text, dessen Wortlaut wechselt, während sich ringsum etwas bewegt: Erst geht der alte, dann kommt der neue.
    /// Ohne das blendet iOS beide ineinander, und einen Moment lang ist keiner zu lesen.
    /// `nil` heißt: gerade kein Text. Der Behälter bleibt dann leer stehen, denn käme er mit dem Text neu dazu, liefe der Übergang darin nicht.
    func swaps(with value: (some Hashable)?, alignment: Alignment = .leading) -> some View {
        ZStack(alignment: alignment) {
            if let value { id(value).transition(.swap) }
        }
    }

    func raised(_ material: RaisedMaterial, in shape: some InsettableShape) -> some View {
        background {
            shape
                .fill(LinearGradient(colors: material.colors, startPoint: .top, endPoint: .bottom))
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.04), .black.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .shadow(color: .black.opacity(material.shadow.opacity), radius: material.shadow.radius, y: material.shadow.y)
        }
        .contentShape(shape)
    }

    /// Hauptaktion. Gesperrt bleibt von ihr ein flacher, zarter Abdruck in derselben Farbe. Er deckt, denn sie schwebt oft über dem Inhalt.
    func mainSurface(_ material: RaisedMaterial = .main, in shape: some InsettableShape, isEnabled: Bool) -> some View {
        modifier(MainSurface(material: material, shape: shape, isEnabled: isEnabled))
    }

    /// Fläche für Inhalte: flach, wie die Abschnitte in den Einstellungen. Tiefe bleibt der Hauptaktion und dem Coach.
    func panel(_ radius: CGFloat = 22) -> some View {
        background(Color.surface, in: .rect(cornerRadius: radius, style: .continuous))
    }

    /// Schwebt über dem Inhalt und sieht aus wie der runde Glasknopf der Kopfleiste. Bewusst ohne `glassEffect` und `.glass`: Steht eigenes Glas
    /// auf einem Bildschirm, stürzt iOS 27 beim Wechsel zum nächsten gelegentlich in Apples Code ab (#138).
    func floating(in shape: some InsettableShape, tint: Color? = nil) -> some View {
        background { FloatingSurface(shape: shape, tint: tint) }.contentShape(shape)
    }

    /// Leiste am unteren Rand, in `safeAreaBar`: durchsichtig wie die Kopfleiste. Die Unschärfe darunter kommt von `.screen()`.
    func bottomBar() -> some View { environment(\.isInBar, true) }

    func screen() -> some View {
        background(Color.ground.ignoresSafeArea())
            .foregroundStyle(Color.ink)
            // Kopf- und Fußleiste bleiben durchsichtig, der Inhalt läuft darunter weich aus.
            .scrollEdgeEffectStyle(.soft, for: .vertical)
    }
}

/// Der Abdruck füllt sich mit der Farbe der fertigen Hauptaktion, soweit das ist, worauf sie wartet. Fertig wölbt sie sich.
private struct MainSurface<S: InsettableShape>: ViewModifier {
    var material: RaisedMaterial
    var shape: S
    var isEnabled: Bool

    @Environment(\.waiting) private var waiting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let gradient = LinearGradient(colors: material.colors, startPoint: .top, endPoint: .bottom)
        let progress = isEnabled ? nil : waiting?.progress
        let filled = LeadingPart(share: progress ?? 1)
        let filling = reduceMotion ? nil : Animation.linear(duration: 0.2)
        content
            .foregroundStyle(isEnabled ? Color.ground : material.lockedText)
            .environment(\.isOnMain, isEnabled)
            // Über der Füllung steht dieselbe Beschriftung in der Farbe der fertigen Hauptaktion, sonst wäre sie dort nicht zu lesen.
            .overlay {
                if progress != nil {
                    content
                        .foregroundStyle(Color.ground)
                        .environment(\.isOnMain, true)
                        .clipShape(filled)
                        .animation(filling, value: progress)
                        .accessibilityHidden(true)
                }
            }
            .background {
                ZStack {
                    shape.fill(Color.ground).fill(gradient.opacity(0.14))
                    // Bleibt unter der fertigen Fläche liegen, damit die volle Füllung ohne Aufhellen in sie übergeht.
                    shape.fill(gradient).clipShape(filled)
                        .animation(filling, value: progress)
                        .opacity(isEnabled || progress != nil ? 1 : 0)
                    Color.clear.raised(material, in: shape).opacity(isEnabled ? 1 : 0)
                }
                .animation(.fade, value: isEnabled)
            }
            .contentShape(shape)
    }
}

/// Der linke Teil einer Fläche, von 0 bis 1.
private struct LeadingPart: Shape {
    var share: Double

    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * min(1, max(0, share)), height: rect.height))
    }
}

private struct FloatingSurface<S: InsettableShape>: View {
    var shape: S
    /// Deckt mehr ab, wo Text auf der Fläche steht.
    var tint: Color?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let light = Color.white.opacity(isDark ? 0.24 : 1)
        shape
            .fill(.regularMaterial)
            .fill(tint ?? .white.opacity(isDark ? 0.07 : 0.4))
            .strokeBorder(LinearGradient(colors: [light, .white.opacity(0), light], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            // Eine größere, deckende Fläche hebt sich im Hellen schon selbst ab, eine kräftige Linie wirkte dort hart.
            .background { shape.inset(by: -0.5).fill(.black.opacity(isDark ? 0.7 : tint == nil ? 0.25 : 0.08)) }
    }
}

extension EnvironmentValues {
    /// Unter dem Knopf läuft Inhalt durch.
    @Entry var isInBar = false
    /// Auf der Hauptaktion, der einzigen Fläche, die im dunklen Design hell ist.
    @Entry var isOnMain = false
    /// Der Knopf ist nur gesperrt, bis etwas fertig ist. Wird mit `waiting(_:progress:)` gesetzt.
    @Entry var waiting: Waiting?
}

extension Shape {
    /// Fläche mit feiner Kante und weichem Schatten: die Sprechblase, und kräftiger die Karte mit einem ausprobierten Zug.
    func softSurface(shadow: Double = 0.07) -> some View {
        fill(Color.surface)
            .stroke(Color.hairline, lineWidth: 1)
            .shadow(color: .black.opacity(shadow), radius: 8, y: 4)
    }
}
