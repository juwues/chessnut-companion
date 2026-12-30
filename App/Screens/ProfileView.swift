import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Wer hier spielt: Name, Spielstärke, woran man gerade arbeitet und die Konten bei Lichess und Chess.com. Die App selbst hat kein Konto.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var isRating = false

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(title: "Profil") {
            Section {
                NameField(prompt: "Dein Name", text: $settings.ownName, contentType: .givenName)
            } header: { SettingsHeader("Name") } footer: {
                SettingsNote("So nennt dich die App, wenn ihr zu zweit spielt, auch auf dem Gerät deines Gegenübers.\(nameSource)")
            }

            Section { strength } header: { SettingsHeader("Spielstärke") } footer: {
                SettingsNote(strengthNote)
            }

            Section {
                if let resolution = model.progress.resolution() {
                    CoachBubble(castsShadow: false) {
                        Text(resolution.advice).fixedSize(horizontal: false, vertical: true)
                        Text("Das folgt aus den Fehlern in deinen letzten Partien und ändert sich mit ihnen. Vor deinem ersten Zug erinnere ich dich daran.")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Color.ink)
                    // Das Ohr ragt über den Kreis hinaus.
                    .padding(.top, 8)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } else {
                    NoResolution(awaitsGames: model.progress.awaitsResolutionGames)
                }
            } header: { SettingsHeader("Dein Vorsatz") }

            OnlineAccounts()
        }
        .sheet(isPresented: $isRating) { StrengthSheet(strength: model.strength) }
    }

    /// Ohne eigenen Namen zeigt die Startseite den eines Kontos. Hier steht, woher er kommt.
    private var nameSource: String {
        guard PlayerNames.tidy(model.settings.ownName) == nil else { return "" }
        guard let platform = ChessPlatform.allCases.first(where: { model.accountName($0) != nil }), let name = model.accountName(platform)
        else { return " Die Angabe ist freiwillig." }
        return " Solange du nichts einträgst, steht auf der Startseite dein Name bei \(platform.title), \(name)."
    }

    private var strengthNote: String {
        switch model.strength?.games {
        case nil: "Gibst du sie selbst an, spielt auch der Computer in neuen Partien auf dieser Stärke."
        case 0: "Deine nächsten Ergebnisse passen den Wert weiter an."
        default: "Eine Schätzung, keine offizielle Wertung. Mit Tipps und zurückgenommenen Zügen fällt sie etwas zu hoch aus."
        }
    }

    @ViewBuilder private var strength: some View {
        if let strength = model.strength {
            SettingsEntry(title: StrengthLevel(elo: strength.elo).title, detail: strength.origin) {
                Button("Ändern") { isRating = true }.accessibilityLabel("Spielstärke ändern")
            }
        } else {
            SettingsEntry(title: "Noch nicht bekannt", detail: "Nach drei Partien gegen den Computer schätzt die App sie von selbst.") {
                Button("Angeben") { isRating = true }.accessibilityLabel("Spielstärke angeben")
            }
        }
    }
}

/// Zeigt, dass es Vorsätze gibt und wie einer entsteht.
private struct NoResolution: View {
    /// Zu wenige ausgewertete Partien. Sonst wiederholt sich gerade kein Fehler.
    var awaitsGames: Bool

    @Environment(AppModel.self) private var model

    var body: some View {
        // So niedrig, dass auf kleinen iPhones darunter noch die Online-Konten hervorschauen. Sonst wirkt die Seite zu Ende.
        VStack(spacing: 8) {
            CoachFigure(size: 56)
            VStack(spacing: 4) {
                Text(awaitsGames ? "Noch keiner" : "Gerade keiner").font(.headline).accessibilityAddTraits(.isHeader)
                Text(awaitsGames ? "Wiederholt sich ein Fehler, mache ich daraus einen Vorsatz und erinnere dich vor deinem ersten Zug daran. Dafür brauche ich mindestens drei Partien."
                        : "In deinen letzten Partien hat sich kein Fehler oft genug wiederholt. Fällt mir wieder einer auf, steht hier dein nächster Vorsatz.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            if awaitsGames { Button("Neue Partie") { model.path.append(.newGame(.computer)) }.buttonStyle(.compact) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
}

/// Die eigene Einschätzung, mit demselben Regler wie für den Computer-Gegner.
private struct StrengthSheet: View {
    var strength: PlayerStrength?

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: OpponentChoice

    init(strength: PlayerStrength?) {
        self.strength = strength
        // Maia reicht am weitesten nach unten, und ihre Zahlen entsprechen der Wertung bei Lichess.
        _choice = State(initialValue: OpponentChoice(.maia(.small, elo: strength?.elo ?? 1200)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    StrengthPicker(choice: $choice, isOwn: true)
                    Text("Der Computer spielt in neuen Partien auf dieser Stärke. Deine nächsten Ergebnisse passen den Wert weiter an.")
                        .font(.footnote)
                        .foregroundStyle(Color.inkMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
            .safeAreaBar(edge: .bottom) { Button("Übernehmen", action: apply).windowAction() }
            .navigationTitle("Wie stark spielst du?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(460)])
    }

    private func apply() {
        if let elo = choice.elo {
            // Wer nichts ändert, behält die Schätzung aus seinen Partien. Der Computer richtet sich trotzdem danach.
            if elo == strength?.elo { model.settings.opponentChoice.wish = elo } else { model.settings.state(strength: elo) }
        }
        dismiss()
    }
}

/// Die Zugänge zu Lichess und Chess.com.
private struct OnlineAccounts: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Section {
            VStack(alignment: .leading, spacing: 16) {
                if let name = model.lichess.name {
                    SettingsEntry(title: "Lichess", detail: "Angemeldet als \(name)", icon: Image(ChessPlatform.lichess.icon)) {
                        Button("Abmelden") { model.lichess.signOut() }.accessibilityLabel("Bei Lichess abmelden")
                    }
                    SettingsToggle(title: "Beendete Partien dort speichern", symbol: "square.and.arrow.up", isOn: $settings.uploadsToLichess)
                } else {
                    SettingsEntry(title: "Lichess", detail: Explanation.lichess, icon: Image(ChessPlatform.lichess.icon)) {
                        Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Anmelden") { model.signInToLichess() }
                            .accessibilityLabel(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden")
                            .disabled(model.lichess.isSigningIn)
                    }
                }
                if let problem = model.lichess.problem { Text(problem.text).foregroundStyle(Color.inkMuted) }
            }
            if let name = model.chessCom.name {
                SettingsEntry(title: "Chess.com", detail: "Verbunden als \(name)", icon: Image(ChessPlatform.chessCom.icon)) {
                    Button("Trennen") { model.chessCom.disconnect() }.accessibilityLabel("Chess.com trennen")
                }
            } else {
                SettingsEntry(title: "Chess.com", detail: Explanation.chessCom, icon: Image(ChessPlatform.chessCom.icon)) {
                    Button("Verbinden") { model.showGames(from: .chessCom) }.accessibilityLabel("Chess.com verbinden")
                }
            }
        } header: { SettingsHeader("Online-Konten") } footer: {
            SettingsNote("Diese App ist unabhängig und gehört weder zu Lichess noch zu Chess.com.")
        }
    }
}

/// Oberste Zeile der Einstellungen, wie in iOS. Nennt die Plattformen, weil man sie sonst in den Einstellungen sucht.
struct ProfileLink: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 40

    var body: some View {
        NavigationLink(value: Route.profile) {
            HStack(spacing: 12) {
                // Bei sehr großer Schrift zählt die Breite für die Wörter.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: ProfileButton.symbol).font(.system(size: size)).foregroundStyle(Color.inkMuted)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.playerName ?? "Profil").font(.title3.weight(.semibold)).lineLimit(2)
                    Text(model.playerName == nil ? "Name, Lichess und Chess.com" : "Profil, Lichess und Chess.com")
                        .font(.footnote).foregroundStyle(Color.inkMuted)
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityLabel(ProfileButton.spoken(model.playerName))
        .accessibilityHint("Name, Spielstärke, Vorsatz und Online-Konten")
    }
}

/// Oben links auf der Startseite, im selben Stil wie der Knopf für die Einstellungen gegenüber.
struct ProfileButton: View {
    static let symbol = "person.crop.circle"
    static func spoken(_ name: String?) -> String { ["Profil", name].compactMap(\.self).joined(separator: ", ") }

    @Environment(AppModel.self) private var model

    var body: some View {
        let name = model.playerName
        NavigationLink(value: Route.profile) {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol).font(.system(size: 22, weight: .medium))
                if let name { Text(name).font(.subheadline.weight(.semibold)).lineLimit(1) }
            }
            .padding(.leading, name == nil ? 0 : 11)
            .padding(.trailing, name == nil ? 0 : 16)
            .frame(minWidth: 44, minHeight: 44)
            .floating(in: .capsule)
        }
        .buttonStyle(.plain)
        // Wie in der Kopfleiste von iOS wächst die Schrift nur begrenzt, dafür zeigt langes Drücken sie groß.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(Self.spoken(name))
        .accessibilityShowsLargeContentViewer { Label(name ?? "Profil", systemImage: Self.symbol) }
    }
}

extension PlayerStrength {
    /// Die Zahl und woher sie kommt. „Elo“ und Zahl bleiben zusammen, wenn der Satz umbricht.
    var origin: String {
        let count = games == 1 ? "1\u{00A0}Partie" : "\(games)\u{00A0}Partien"
        if games == 0 { return "Elo\u{00A0}\(elo), von dir angegeben" }
        return "Elo\u{00A0}etwa\u{00A0}\(elo), " + (isStated ? "aus deiner Angabe und \(count) danach" : "geschätzt aus deinen letzten \(count)")
    }
}
