import SwiftUI

// Bedienelemente der App. Regeln: docs/DESIGN.md, „Komponenten“.

/// Reagiert nur auf den Druck, ohne eigenes Aussehen: für Listenzeilen und Kacheln.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Die wichtigste Aktion, volle Breite. Höchstens eine je Bildschirm.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color.ground)
            .background(Color.ink, in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Weitere Aktionen, volle Breite.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color.ink)
            .outlined(14)
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Kleine Aktion in einer Zeile, so breit wie ihr Text.
struct CompactButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(configuration.role == .destructive ? Color.blunder : Color.ink)
            .outlined(10)
            .pressable(configuration.isPressed, isEnabled)
    }
}

/// Reiner Textknopf für Nebensachen wie „Schließen“.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.inkMuted)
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
    /// Tippbare Fläche: der Rahmen trennt sie auch auf hellem Grund klar ab.
    func outlined(_ radius: CGFloat = 14) -> some View {
        background(Color.surface, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.outline, lineWidth: 1) }
            .contentShape(Rectangle())
    }

    fileprivate func pressable(_ isPressed: Bool, _ isEnabled: Bool) -> some View {
        opacity(isEnabled ? (isPressed ? 0.75 : 1) : 0.4)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }
}

/// Der Systemschalter in Grün: Mit der Textfarbe als Ton verschwände im Dunkeln der weiße Knopf.
/// Wird einmal in `CompanionApp` gesetzt.
struct CompanionToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Color.active)
    }
}

/// Umschalter zwischen wenigen gleichrangigen Möglichkeiten.
struct SegmentedChoice<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var title: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { selection = option } label: {
                    Text(title(option))
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isSelected ? .white : Color.ink)
                        .background(isSelected ? Color.active : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .outlined()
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
                    if isSelected { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.active, lineWidth: 3) }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.active, in: .circle)
                            .offset(x: 5, y: -5)
                    }
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
