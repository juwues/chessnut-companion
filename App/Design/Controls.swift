import SwiftUI

// Bedienelemente der App. Regeln: docs/DESIGN.md, „Komponenten“.

/// Reagiert nur auf den Druck, ohne eigenes Aussehen: für Listenzeilen und Kacheln.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pressable(configuration.isPressed, true)
    }
}

/// Die wichtigste Aktion, volle Breite. Höchstens eine je Bildschirm.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .wideLabel()
            .foregroundStyle(Color.ground)
            .raised(.main, in: .rect(cornerRadius: 20, style: .continuous))
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Weitere Aktionen, volle Breite.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .wideLabel()
            .tinted(configuration.role, in: .rect(cornerRadius: 20, style: .continuous))
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Kleine Aktion in einer Zeile als Pill, wie „Laden“ im App Store.
struct CompactButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .frame(minWidth: 44, minHeight: 36)
            .tinted(configuration.role, in: .capsule)
            // Sichtbar 36 pt hoch, tippbar 44.
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Reiner Textknopf für Nebensachen wie „Schließen“.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(configuration.role == .destructive ? Color.blunder : Color.action)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .pressable(configuration.isPressed, isEnabled)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var primary: PrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == SecondaryButtonStyle { static var secondary: SecondaryButtonStyle { .init() } }
extension ButtonStyle where Self == CompactButtonStyle { static var compact: CompactButtonStyle { .init() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { .init() } }

extension View {
    /// Tippbare Fläche für eigene Kacheln und Eingabefelder.
    func outlined(_ radius: CGFloat = 22) -> some View {
        panel(radius)
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1) }
            .contentShape(Rectangle())
    }

    /// Farbige Schrift auf zarter Tönung: das Zeichen für „hier kannst du tippen“.
    func tinted(_ role: ButtonRole? = nil, in shape: some Shape) -> some View {
        let color = role == .destructive ? Color.blunder : Color.action
        return foregroundStyle(color)
            .background(color.opacity(0.14), in: shape)
            .contentShape(shape)
    }

    fileprivate func wideLabel() -> some View {
        multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
    }

    fileprivate func pressable(_ isPressed: Bool, _ isEnabled: Bool) -> some View {
        opacity(isEnabled ? (isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.2), value: isPressed)
    }
}

/// Der Systemschalter in Grün: Mit der Textfarbe als Ton verschwände im Dunkeln der weiße Knopf.
/// Wird einmal in `CompanionApp` gesetzt.
struct CompanionToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Color.active)
    }
}

/// Werkzeug während der Partie: Symbol mit Beschriftung in einer schwebenden Leiste.
struct ToolButton: View {
    var title: String
    var symbol: String
    var isEnabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22).foregroundStyle(Color.action)
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .glassEffect(.regular.tint(Color.surface.opacity(0.6)).interactive(), in: .capsule)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle())
        .disabled(!isEnabled)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

/// Läuft leer, bis etwas von selbst weitergeht. Umschließt den Knopf, der nicht darauf wartet.
struct CountdownRing: View {
    var range: Range<ContinuousClock.Instant>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : nil)) { _ in
            let left = ContinuousClock.now.duration(to: range.upperBound) / range.lowerBound.duration(to: range.upperBound)
            ZStack {
                Circle().stroke(Color.action.opacity(0.14), lineWidth: 2.5)
                Circle().trim(from: 0, to: min(1, max(0, left))).stroke(Color.action, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Kleine Antwortknöpfe nebeneinander, bei sehr großer Schrift untereinander.
struct AnswerButtons<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout { content }.buttonStyle(.compact)
    }
}

/// Was man selten ändert: eine Zeile mit dem gewählten Wert als Menü, darunter ein Satz dazu.
struct ChoiceRow<Value: Hashable>: View {
    var title: String
    var options: [Value]
    @Binding var selection: Value
    var note: String
    var valueTitle: (Value) -> String
    /// Ausführlicher als der Wert in der Zeile.
    var menuTitle: ((Value) -> String)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift untereinander, sonst stünde der Wert Wort für Wort in einer schmalen Spalte.
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 0) {
            layout {
                Text(title).font(.headline)
                if !isLarge { Spacer() }
                Menu(valueTitle(selection)) {
                    Picker(title, selection: $selection) {
                        ForEach(options, id: \.self) { Text((menuTitle ?? valueTitle)($0)).tag($0) }
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.compact)
                .accessibilityLabel("\(title), \(valueTitle(selection))")
            }
            Text(note)
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Umschalter zwischen wenigen gleichrangigen Möglichkeiten.
struct SegmentedChoice<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var title: (Value) -> String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift untereinander, sonst brächen die Wörter mittendrin um.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { selection = option } label: {
                    Text(title(option))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isSelected ? .white : Color.ink)
                        .background { if isSelected { Color.clear.raised(.active, in: .rect(cornerRadius: 22)) } }
                        .contentShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.ink.opacity(0.09), in: .rect(cornerRadius: 25))
        .animation(.easeOut(duration: 0.15), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Auswahlkachel. Die gewählte erkennt man an Rahmen und Haken, nicht nur an der Farbe.
struct ChoiceTile<Content: View>: View {
    var isSelected: Bool
    var action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            content
                .outlined()
                .overlay {
                    if isSelected { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.active, lineWidth: 3) }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .raised(.active, in: .circle)
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
