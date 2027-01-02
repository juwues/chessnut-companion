import ChessDomain
import SwiftUI

// Bedienelemente der App. Regeln: docs/DESIGN.md, Zweck jedes Bausteins: docs/UI.md.

/// Reagiert nur auf den Druck, ohne eigenes Aussehen: für Listenzeilen und Kacheln.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pressable(configuration.isPressed)
    }
}

/// Worauf ein gesperrter Knopf wartet.
struct Waiting: Equatable {
    /// Von 0 bis 1. `nil`, wenn offen ist, wie lange es dauert.
    var progress: Double?
}

extension View {
    /// Sperrt einen Knopf, bis von selbst fertig ist, was er braucht, und zeigt das an ihm. Die Beschriftung sagt, worauf er wartet.
    /// `progress` von 0 bis 1 füllt die Hauptaktion. Ohne ihn und an allen anderen Knöpfen dreht sich ein kleiner Ladekreis.
    func waiting(_ isWaiting: Bool, progress: Double? = nil) -> some View {
        environment(\.waiting, isWaiting ? Waiting(progress: progress) : nil).disabled(isWaiting)
    }
}

struct WaitingIndicator: View {
    var body: some View { ProgressView().controlSize(.small).tint(Color.inkMuted).accessibilityHidden(true) }
}

/// Beschriftung eines Knopfs, beim Warten mit Ladekreis davor.
private struct ButtonLabel<Content: View>: View {
    var content: Content
    var showsProgress = false
    @Environment(\.waiting) private var waiting

    var body: some View {
        HStack(spacing: 8) {
            if let waiting, !showsProgress || waiting.progress == nil { WaitingIndicator() }
            content
        }
    }
}

/// Die wichtigste Aktion, volle Breite. Höchstens eine je Bildschirm.
struct PrimaryButtonStyle: ButtonStyle {
    var material = RaisedMaterial.main
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ButtonLabel(content: configuration.label, showsProgress: true)
            .font(.headline)
            .wideLabel(height: controlSize == .small ? 48 : 56)
            .mainSurface(material, in: shape, isEnabled: isEnabled)
            .pressable(configuration.isPressed)
            .opaqueInBar(shape)
    }
}

/// Weitere Aktionen, volle Breite.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ButtonLabel(content: configuration.label)
            .font(.headline)
            .wideLabel()
            .tinted(configuration.role, in: shape, isEnabled: isEnabled)
            .pressable(configuration.isPressed)
            .opaqueInBar(shape)
    }
}

/// Kleine Aktion in einer Zeile als Pill, wie „Laden“ im App Store.
struct CompactButtonStyle: ButtonStyle {
    /// Siehe `onPicture(in:)`.
    var isOnPicture = false
    /// Nur ein Zeichen ohne Wort: Die Pill wird zum Kreis.
    var isRound = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        ButtonLabel(content: configuration.label)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, isRound ? 5 : 18)
            .padding(.vertical, 6)
            .frame(minWidth: isRound ? 36 : 44, minHeight: 36)
            // Verschwindet das Wort, schließt sich der Rand darüber.
            .clipShape(.capsule)
            .modifier(CompactSurface(isOnPicture: isOnPicture, role: configuration.role, isEnabled: isEnabled))
            // Sichtbar 36 pt hoch, tippbar 44. Auch der Kreis, er bleibt dabei am linken Rand.
            .frame(minWidth: 44, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .pressable(configuration.isPressed)
    }
}

private struct CompactSurface: ViewModifier {
    var isOnPicture: Bool
    var role: ButtonRole?
    var isEnabled: Bool

    func body(content: Content) -> some View {
        if isOnPicture { content.onPicture(in: .capsule) } else { content.tinted(role, in: .capsule, isEnabled: isEnabled) }
    }
}

/// Ein Zeichen ohne Wort, wo die Kopfleiste von iOS fehlt: in der Partie im Querformat.
struct RoundButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 16, weight: .semibold))
            .frame(width: 36, height: 36)
            .tinted(configuration.role, in: .circle)
            // Sichtbar 36 pt, tippbar 44.
            .padding(4)
            .contentShape(Rectangle())
            .pressable(configuration.isPressed)
    }
}

/// Reiner Textknopf für Nebensachen wie „Schließen“.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let color = configuration.role == .destructive ? Color.blunder : .action
        ButtonLabel(content: configuration.label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isEnabled ? color : color.locked)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .pressable(configuration.isPressed)
    }
}

/// Räumt etwas weg, das im Bildschirm steht: eine Blase von Jess (`CoachBubble.dismiss`) oder die Karte mit den Neuerungen. Grau, denn grün ist nur, was weiterführt.
struct DismissButton: View {
    var label = "Hinweis schließen"
    /// Läuft sie ab, schließt sich die Nachricht von selbst.
    var countdown: Range<ContinuousClock.Instant>?
    /// Was danach geschieht, für VoiceOver.
    var hint = ""
    var action: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var scaledSide: CGFloat = 28

    var body: some View {
        let side = min(scaledSide, 36)
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: side * 0.43, weight: .bold)).foregroundStyle(Color.inkMuted)
                .frame(width: side, height: side)
                .background(Color.ink.opacity(0.09), in: .circle)
                .background { if let countdown { CountdownRing(range: countdown).padding(-4) } }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        // So schließt der Kreis mit dem Rand des Textes ab, nicht die größere Fläche zum Tippen.
        .padding(.trailing, (side - 44) / 2)
    }
}

/// Schließt ein Fenster oder eine Seite ohne „Zurück“: das runde X von iOS. In Fenstern oben links, auf Seiten siehe `CloseToolbarItem`.
struct CloseButton: View {
    var action: () -> Void

    var body: some View { Button("Schließen", systemImage: "xmark", role: .close, action: action).tint(Color.ink) }
}

/// Auf einer Seite, mit der etwas zu Ende ist. Links führte der Knopf dem Ort nach zurück, hier geht es weiter: ganz rechts, nach allen anderen.
struct CloseToolbarItem: ToolbarContent {
    var action: () -> Void

    var body: some ToolbarContent {
        // Auf einer gemeinsamen Fläche mit „Teilen“ und „Mehr“ sähe der Ausgang aus wie eines von drei Werkzeugen.
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { CloseButton(action: action) }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { .init() }
    /// Hauptaktion, die das Zusatzpaket freischaltet.
    static var unlock: PrimaryButtonStyle { .init(material: .extra) }
}
extension ButtonStyle where Self == SecondaryButtonStyle { static var secondary: SecondaryButtonStyle { .init() } }
extension ButtonStyle where Self == CompactButtonStyle { static var compact: CompactButtonStyle { .init() } }
extension ButtonStyle where Self == RoundButtonStyle { static var round: RoundButtonStyle { .init() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { .init() } }

extension View {
    /// Tippbare Fläche für eigene Kacheln und Eingabefelder.
    func outlined(_ radius: CGFloat = 22) -> some View {
        panel(radius)
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1) }
            .contentShape(Rectangle())
    }

    /// Tippbare Fläche, die sich auswählen lässt.
    func selectable(_ isSelected: Bool, radius: CGFloat = 22) -> some View {
        outlined(radius)
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.active, lineWidth: 3) }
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

    /// Nebenaktion: dunkle Schrift auf Elfenbein, neben der grünen Hauptaktion bewusst neutral.
    /// Gesperrt sind beide leiser. Einfach durchscheinend wäre die Beschriftung kaum zu lesen.
    func tinted(_ role: ButtonRole? = nil, in shape: some Shape, isEnabled: Bool = true) -> some View {
        let color = role == .destructive ? Color.blunder : Color.ink
        return foregroundStyle(isEnabled ? color : color.locked)
            .background(Color.quiet.opacity(isEnabled ? 1 : 0.5), in: shape)
            .contentShape(shape)
    }

    /// Knopf auf einem Bild: Weiß auf dunklem Milchglas bleibt lesbar, was auch immer dahinter liegt. Eine zarte Tönung ginge dort unter.
    func onPicture(in shape: some Shape) -> some View {
        foregroundStyle(.white)
            .background(Color(red: 0x0C / 255, green: 0x22 / 255, blue: 0x13 / 255).opacity(0.5), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay { shape.stroke(.white.opacity(0.22), lineWidth: 0.5) }
            .contentShape(shape)
            .environment(\.colorScheme, .dark)
    }

    fileprivate func wideLabel(height: CGFloat = 56) -> some View {
        multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: height)
    }

    /// In einer Leiste läuft Inhalt unter dem Knopf durch. Er darf nicht durch die zarte Tönung scheinen.
    fileprivate func opaqueInBar(_ shape: some Shape) -> some View { modifier(BarBase(shape: shape)) }

    fileprivate func pressable(_ isPressed: Bool) -> some View {
        opacity(isPressed ? 0.75 : 1)
            .scaleEffect(isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.2), value: isPressed)
    }
}

private struct BarBase<S: Shape>: ViewModifier {
    var shape: S
    @Environment(\.isInBar) private var isInBar

    func body(content: Content) -> some View { content.background(isInBar ? Color.ground : .clear, in: shape) }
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
    var icon: Image
    var isEnabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) { ToolLabel(title: title, icon: icon) }
            .buttonStyle(PressStyle())
            .disabled(!isEnabled)
            .accessibilityShowsLargeContentViewer { Label { Text(title) } icon: { icon } }
    }
}

extension ToolButton {
    init(title: String, symbol: String, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.init(title: title, icon: Image(systemName: symbol), isEnabled: isEnabled, action: action)
    }
}

private struct ToolLabel: View {
    var title: String
    var icon: Image
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 4) {
            icon.font(.system(size: 18, weight: .semibold)).frame(height: 22)
            Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 8)
        }
        // Nur die Beschriftung wird blass. Verblasste die Fläche mit, stünde der Text darunter lesbar im Knopf.
        .opacity(isEnabled ? 1 : 0.4)
        .frame(maxWidth: .infinity, minHeight: 56)
        .floating(in: .capsule)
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
                Circle().stroke(Color.action.opacity(0.14), lineWidth: ProgressArc.width)
                ProgressArc(share: left)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Der farbige Teil eines Rings, von oben im Uhrzeigersinn.
private struct ProgressArc: View {
    static let width = 2.5
    var share: Double

    var body: some View {
        Circle().trim(from: 0, to: min(1, max(0, share))).stroke(Color.action, style: .init(lineWidth: Self.width, lineCap: .round)).rotationEffect(.degrees(-90))
    }
}

/// Lädt etwas Großes, wie im App Store: Aus der Pill wird ein Ring, der den Fortschritt zeigt, und das X darin bricht ab.
struct DownloadButton: View {
    /// Was geladen wird. Hört man, sieht man aber nicht, denn es steht schon in der Zeile.
    var name: String
    var title = "Laden"
    /// Von 0 bis 1. `nil`, solange nichts lädt, und genau 0, bis die ersten Daten da sind.
    var progress: Double?
    var start: () -> Void
    var cancel: () -> Void

    /// Die Aufschrift vor dem Antippen. Ihre Breite bleibt auch dem Ring.
    @State private var lastTitle: String?
    @ScaledMetric(relativeTo: .subheadline) private var cross: CGFloat = 13
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLoading: Bool { progress != nil }

    var body: some View {
        Button(action: isLoading ? cancel : start) {
            // Der Ring behält den Platz der Pill, sonst bräche der Text daneben beim Antippen neu um.
            label(isLoading ? lastTitle ?? title : title).hidden()
                .overlay {
                    // Der Ring ist so hoch wie die Pill, bei jeder Schriftgröße. Bei sehr großer steht er unter dem Text und beginnt mit ihm.
                    GeometryReader { pill in
                        surface(ringSide: pill.size.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                    }
                }
                // Sichtbar 36 pt, tippbar 44.
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(reduceMotion ? nil : .page, value: isLoading)
        .accessibilityLabel(isLoading ? "Laden von \(name) abbrechen" : "\(name) \(title.lowercased())")
        .accessibilityValue(progress.map { $0 > 0 ? "\(Int($0 * 100)) Prozent" : "Wird vorbereitet" } ?? "")
        .accessibilityAddTraits(isLoading ? .updatesFrequently : [])
        .onChange(of: isLoading ? nil : title, initial: true) { _, title in lastTitle = title ?? lastTitle }
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).fixedSize().padding(.horizontal, 18).padding(.vertical, 6).frame(minHeight: 36)
    }

    private func surface(ringSide: CGFloat) -> some View {
        Capsule()
            .fill(Color.quiet.opacity(isLoading ? 0 : 1))
            .overlay { Capsule().inset(by: ProgressArc.width / 2).stroke(Color.action.opacity(isLoading ? 0.2 : 0), lineWidth: ProgressArc.width) }
            .frame(maxWidth: isLoading ? ringSide : .infinity)
            .overlay {
                if let progress {
                    ring(progress).padding(ProgressArc.width / 2).frame(width: ringSide, height: ringSide)
                        .overlay { Image(systemName: "xmark").font(.system(size: cross, weight: .bold)) }
                        .transition(.swap)
                } else {
                    label(title).transition(.swap)
                }
            }
            .foregroundStyle(Color.ink)
    }

    private func ring(_ progress: Double) -> some View {
        ZStack {
            if progress > 0 {
                // Ein erster Punkt ist gleich zu sehen, auch wenn der Download groß ist.
                ProgressArc(share: max(0.02, progress)).animation(.linear(duration: 0.2), value: progress).transition(.swap)
            } else if !reduceMotion {
                // Nach der Uhr gedreht wie die Punkte in `TypingIndicator`. Stünde der Bogen still, sähe er aus wie ein Viertel Fortschritt.
                TimelineView(.animation) { context in
                    ProgressArc(share: 0.25).rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
                }
                .transition(.swap)
            } else {
                Color.clear
            }
        }
        .animation(.fade, value: progress > 0)
    }
}

/// Kleine Antwortknöpfe nebeneinander, bei sehr großer Schrift untereinander.
struct AnswerButtons<Content: View>: View {
    /// Untereinander stehen sie an dieser Kante, auf der Seite des Nutzers also rechts.
    var alignment = HorizontalAlignment.leading
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: alignment, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout { content }.buttonStyle(.compact)
    }
}

/// Worum es in einem Fenster gerade geht, mit einem Satz dazu.
struct WindowMessage: View {
    var title: String
    var text: String?

    init(_ title: String, _ text: String? = nil) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let text { Text(text).foregroundStyle(Color.inkMuted) }
        }
    }
}

struct WindowTip {
    var symbol: String
    var title: String?
    var text: String
}

/// Mehrere Dinge, die in einem Fenster zu prüfen oder zu tun sind, jedes mit seinem Zeichen.
struct WindowTips: View {
    var tips: [WindowTip]

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var iconWidth: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(tips, id: \.text) { tip in
                // Bei sehr großer Schrift gehört die ganze Breite den Wörtern.
                let isLarge = typeSize.isAccessibilitySize
                let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                layout {
                    Image(systemName: tip.symbol).font(.body.weight(.semibold)).foregroundStyle(Color.inkMuted).frame(width: isLarge ? nil : iconWidth)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = tip.title { Text(title).fontWeight(.semibold) }
                        Text(tip.text).foregroundStyle(tip.title == nil ? Color.ink : .inkMuted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
    }
}

/// Hier steht noch nichts: der Coach, ein Satz von ihm und der Weg, der das ändert.
struct EmptyNotice<Actions: View>: View {
    var text: String
    var actions: Actions

    init(_ text: String, @ViewBuilder actions: () -> Actions) {
        self.text = text
        self.actions = actions()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 16) {
                    CoachFigure(size: 72)
                    Text(text).font(.title3).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 8) { actions }
            }
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }
}

extension Button {
    /// Hauptaktion am unteren Rand eines Fensters.
    @MainActor func windowAction() -> some View {
        buttonStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bottomBar()
    }
}

/// Was man selten ändert, in einer Fläche: je Zeile links der Name, rechts der aktuelle Wert.
struct OptionList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    row.padding(.horizontal, 16).frame(minHeight: 52)
                }
            }
        }
        .panel()
    }
}

/// Hinter dem Wert, der ein Menü öffnet.
struct MenuChevron: View {
    var body: some View { Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)) }
}

/// Worum es in einer Zeile geht, darunter leise ein Satz dazu.
struct RowLabel: View {
    var title: String
    var detail: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.inkMuted)
                    .multilineTextAlignment(.leading)
                    // Bei sehr großer Schrift passt ein langes Wort in keine Zeile, dann ist die Trennung besser.
                    .unhyphenated(!typeSize.isAccessibilitySize)
                    // Sonst kürzt eine Zeile mit mehreren Einträgen den Satz, statt ihn umzubrechen.
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    /// Deutsche Texte trennt iOS von selbst, neben einem Knopf schon bei „syn-chronisiere“. Als englisch gesetzt bleibt das Wort ganz.
    func unhyphenated(_ isEnabled: Bool = true) -> some View { typesettingLanguage(Locale.Language(identifier: "en"), isEnabled: isEnabled) }
}

/// Zeile in `OptionList` mit dem Wert als Menü. Was die einzelnen Werte bedeuten, steht erst im Menü, wo man es braucht.
struct ChoiceRow<Value: Hashable>: View {
    var title: String
    /// Nur für Begriffe, die es außerhalb dieser App nicht gibt.
    var detail: String?
    var options: [Value]
    @Binding var selection: Value
    /// Leise über der Auswahl im Menü.
    var menuNote: String?
    var valueTitle: (Value) -> String
    /// Ausführlicher als der Wert in der Zeile.
    var menuTitle: ((Value) -> String)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift untereinander, sonst stünde der Wert Wort für Wort in einer schmalen Spalte.
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        Menu {
            picker
        } label: {
            layout {
                RowLabel(title: title, detail: detail).foregroundStyle(Color.ink)
                if !isLarge { Spacer(minLength: 0) }
                HStack(spacing: 6) {
                    Text(valueTitle(selection)).multilineTextAlignment(isLarge ? .leading : .trailing)
                    MenuChevron()
                }
                .foregroundStyle(Color.inkMuted)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(title), \(valueTitle(selection))")
        .accessibilityHint(detail ?? menuNote ?? "")
    }

    private var picker: some View {
        // Die Auswahl bildet im Menü schon einen eigenen Abschnitt. Eine Überschrift darum herum ließe iOS weg.
        Picker(menuNote ?? title, selection: $selection) {
            ForEach(options, id: \.self) { Text((menuTitle ?? valueTitle)($0)).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsVisibility(menuNote == nil ? .hidden : .visible)
    }
}

/// Zeile in `OptionList` zum Ein- und Ausschalten.
struct ToggleRow: View {
    var title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { RowLabel(title: title, detail: detail) }
        .padding(.vertical, 8)
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
    }
}

/// Umschalter zwischen wenigen gleichrangigen Möglichkeiten.
struct SegmentedChoice<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var title: (Value) -> String
    /// Steht vor dem Text und zeigt die Farbe einer Seite.
    var piece: ((Value) -> Piece)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift untereinander, sonst brächen die Wörter mittendrin um.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { selection = option } label: {
                    HStack(spacing: 8) {
                        if let piece { PieceTile(piece: piece(option), size: 30) }
                        // Neben der Figur stehen Namen, die beliebig lang sein können.
                        Text(title(option)).lineLimit(piece == nil ? nil : 1)
                    }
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
        .animation(.fade, value: selection)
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
            content.selectable(isSelected)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Eine Person zur Wahl: runde Fläche mit Anfangsbuchstabe oder Symbol, darunter der Name.
struct PersonTile<Face: View>: View {
    var name: String
    var isSelected = false
    var action: () -> Void
    @ViewBuilder var face: Face

    /// Wächst mit der Schrift, damit Namen auch groß lesbar bleiben.
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 72

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                face
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 64, height: 64)
                    .selectable(isSelected, radius: 32)
                Text(name).font(.footnote).lineLimit(1).truncationMode(.middle)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
