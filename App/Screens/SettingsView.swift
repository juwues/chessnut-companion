import Coach
import EngineKit
import PlaySession
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(title: "Einstellungen", titleSize: .large) {
            Section {
                NavigationLink(value: Route.boardSettings) {
                    LabeledContent {
                        // Ohne Brett steht hier nichts: „Nicht verbunden“ passt auf kleinen iPhones nicht daneben.
                        if model.hub.state.isConnected { ConnectedLabel("Verbunden") }
                    } label: {
                        SettingsLabel("Physisches Brett", icon: Image(.physicalBoard))
                    }
                }
                NavigationLink(value: Route.opponentSettings) { SettingsLabel("Computer-Gegner", symbol: GameKind.computer.symbol) }
                NavigationLink(value: Route.coachSettings) { SettingsLabel("Coach", symbol: "text.bubble") }
            }

            Section {
                Picker(selection: $settings.readAloud) {
                    ForEach(ReadAloud.all.choices, id: \.self) { Text($0.title()).tag($0) }
                } label: { SettingsLabel("Ansagen", symbol: "speaker.wave.2") }
            } footer: {
                SettingsNote("Sagt während der Partie die Züge deines Gegners und die Hinweise des Coachs an, auch wenn das iPhone auf stumm geschaltet ist.")
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    if let name = model.lichess.name {
                        SettingsEntry(title: "Lichess", detail: "Angemeldet als \(name)", symbol: ChessPlatform.lichess.symbol) {
                            Button("Abmelden") { model.lichess.signOut() }.accessibilityLabel("Bei Lichess abmelden")
                        }
                        SettingsToggle(title: "Beendete Partien dort speichern", symbol: "square.and.arrow.up", isOn: $settings.uploadsToLichess)
                    } else {
                        SettingsEntry(title: "Lichess", detail: Explanation.lichess, symbol: ChessPlatform.lichess.symbol) {
                            Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Anmelden") { model.signInToLichess() }
                                .accessibilityLabel(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden")
                                .disabled(model.lichess.isSigningIn)
                        }
                    }
                    if let problem = model.lichess.problem { Text(problem.text).foregroundStyle(Color.inkMuted) }
                }
                if let name = model.chessCom.name {
                    SettingsEntry(title: "Chess.com", detail: "Verbunden als \(name)", symbol: ChessPlatform.chessCom.symbol) {
                        Button("Trennen") { model.chessCom.disconnect() }.accessibilityLabel("Chess.com trennen")
                    }
                } else {
                    SettingsEntry(title: "Chess.com", detail: Explanation.chessCom, symbol: ChessPlatform.chessCom.symbol) {
                        Button("Verbinden") { model.showGames(from: .chessCom) }.accessibilityLabel("Chess.com verbinden")
                    }
                }
            } header: { SettingsHeader("Schachplattformen") }

            Section {
                Picker(selection: $settings.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: { SettingsLabel("Darstellung", symbol: "circle.lefthalf.filled") }
                SettingsEntry(title: "Einführung", symbol: "book") {
                    Button("Ansehen") { model.isShowingIntro = true }.accessibilityLabel("Einführung ansehen")
                }
                NavigationLink { LicensesView() } label: { SettingsLabel("Lizenzen", symbol: "doc.text") }
            }
        }
    }
}

/// Verbindung zum Brett und was es während der Partie zeigt.
struct BoardSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        let live = model.hub.state.isConnected ? model.hub.livePlacement : nil
        SettingsPage(title: "Physisches Brett") {
            // Wie im Fenster, das es sucht: Farbe hat es erst verbunden, dann steht darauf, was wirklich darauf steht.
            TableBoard(placement: live ?? .start)
                .saturation(live == nil ? 0 : 1)
                .frame(width: 240)
                .frame(maxWidth: .infinity)
                .animation(.page, value: live == nil)
                .accessibilityHidden(true)
        } content: {
            Section {
                if model.hub.state.isConnected {
                    VStack(alignment: .leading, spacing: 8) {
                        BoardStatusRow(hasMenu: false)
                        // Zuerst nebeneinander. Reicht die Breite nicht, bräche sonst die Beschriftung um.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { connectedActions }.fixedSize()
                            VStack(alignment: .leading, spacing: 8) { connectedActions }
                        }
                        .buttonStyle(.compact)
                    }
                    .padding(.vertical, 4)
                } else {
                    SettingsEntry(title: "Nicht verbunden") { ConnectBoardButton(title: "Verbinden").accessibilityLabel("Brett verbinden") }
                }
            }

            Section {
                SettingsToggle(title: "Zielfelder leuchten lassen", detail: "Sobald du eine Figur anhebst", isOn: $settings.showsLegalTargets)
                SettingsToggle(title: "Gegnerzug blinken lassen", detail: "Bis du ihn auf dem Brett nachgezogen hast", isOn: $settings.blinksOpponentMove)
                SettingsToggle(title: "Töne am Brett", detail: "Beim Gegnerzug und wenn eine Figur falsch steht oder beim Aufstellen übrig ist", isOn: $settings.playsBoardTones)
            }
        }
    }

    @ViewBuilder private var connectedActions: some View {
        BoardTestButton()
        Button("Trennen") { model.disconnectBoard() }
    }
}

/// Engine, Tempo und Maia-Modelle der Computergegner.
struct OpponentSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(title: "Computer-Gegner") {
            Section {
                SettingsChoice(title: "Engine", options: OpponentChoice.Engine.allCases, selection: $settings.opponentChoice.engine) { ($0.title, $0.detail) }
            } header: { SettingsHeader("Engine") } footer: {
                SettingsNote("Die Vorauswahl für neue Partien.")
            }

            Section {
                Picker("Tempo des Gegners", selection: $settings.opponentPace) {
                    ForEach(OpponentPace.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } footer: {
                SettingsNote("Natürlich heißt: mal schneller, mal langsamer, je nach Stellung.")
            }

            Section {
                let ready = MaiaModel.allCases.filter { model.library.state($0) == .ready }
                if ready.count > 1 {
                    Picker("Modell für neue Partien", selection: $settings.opponentChoice.maiaModel) {
                        ForEach(ready, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                ForEach(MaiaModel.allCases, id: \.self) { ModelRow(item: $0, showsSize: true) }
            } header: { SettingsHeader("Maia-Modelle") } footer: {
                SettingsNote("Bei Maia 3 entspricht die Elo-Zahl der Wertung auf Lichess.")
            }
        }
    }
}

/// Live-Coach und der Zugang zur KI.
struct CoachSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var secret = ""
    @State private var usesOwnKey = false
    @State private var asksForConsent = false
    @State private var problem: String?
    @FocusState private var isTyping: Bool

    /// Womit der Nutzer sich verbinden würde.
    private var offered: CoachAccess { usesOwnKey || !model.coachAccount.offersInvitation ? .claude : .invitation }

    private var canConnect: Bool { !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        @Bindable var settings = model.settings
        let account = model.coachAccount
        // Neben der Tastatur ist auf kleinen iPhones nur Platz für das Feld und seinen Knopf.
        SettingsPage(title: "Coach", showsPicture: !isTyping) {
            introduction(isLive: settings.liveCoach)
        } content: {
            Section { SettingsToggle(title: "Live-Coach", detail: Explanation.liveCoach, isOn: $settings.liveCoach) }

            Section {
                if let access = account.access {
                    VStack(alignment: .leading, spacing: 8) {
                        SettingsEntry(title: access.title, detail: "Verbunden") { Button("Trennen", action: disconnect) }
                        if let problem { problemText(problem) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        field.frame(minHeight: 44)
                        if let problem { problemText(problem) }
                        Button(account.isConnecting ? "Code wird geprüft" : "Verbinden") { asksForConsent = true }
                            .buttonStyle(.compact)
                            .disabled(account.isConnecting || !canConnect)
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    if account.offersInvitation {
                        Button(usesOwnKey ? "Einladungscode verwenden" : "Eigenen Claude-Schlüssel verwenden") {
                            usesOwnKey.toggle()
                            secret = ""
                            problem = nil
                        }
                        .buttonStyle(.quiet)
                        .disabled(account.isConnecting)
                    }
                }
            } header: { SettingsHeader("Erweiterte Intelligenz") } footer: {
                SettingsNote(note(account.access ?? offered))
            }
        }
        // Vor dem Verbinden, damit keine Anfrage ohne Zustimmung hinausgeht und niemand mitten in der Partie gefragt wird.
        .alert("Stellungen an die KI senden?", isPresented: $asksForConsent) {
            Button("Nicht erlauben", role: .cancel) {}
            Button("Erlauben") { connect() }
        } message: {
            Text("Stellungen, Züge und Bewertungen deiner Partien und deine Spielstärke gehen dann an \(offered.recipient). Namen und Angaben zu deinem Gerät sind nicht dabei.")
        }
    }

    /// Er stellt sich selbst vor und macht vor, wie er sich in der Partie meldet. Der Schalter darunter ändert, was er sagt.
    private func introduction(isLive: Bool) -> some View {
        CoachBubble(style: .large, mood: isLive ? .pleased : .calm, title: isLive ? "Ich passe mit auf" : "Ich warte, bis du fragst", figure: 104, castsShadow: false) {
            Text(isLive ? "Zum Beispiel so: „Deine Dame steht jetzt ungeschützt, der Läufer kann sie schlagen.“"
                : "Während der Partie melde ich mich nicht von selbst. Danach gehe ich sie gern mit dir durch.")
                .fixedSize(horizontal: false, vertical: true)
                .id(isLive)
                .transition(.swap)
        }
        .animation(.page, value: isLive)
        // Sein Ohr ragt über den Kreis hinaus.
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var field: some View {
        Group {
            switch offered {
            case .invitation:
                TextField("Einladungscode", text: $secret, prompt: Text("Einladungscode").foregroundStyle(Color.inkMuted))
            case .claude:
                SecureField("Claude-API-Schlüssel", text: $secret, prompt: Text("Claude-API-Schlüssel").foregroundStyle(Color.inkMuted))
                    .textContentType(.password)
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .submitLabel(.go)
        .focused($isTyping)
        .onSubmit { if canConnect { asksForConsent = true } }
        .disabled(model.coachAccount.isConnecting)
    }

    private func problemText(_ text: String) -> some View { Text(text).foregroundStyle(Color.inkMuted) }

    private func note(_ access: CoachAccess) -> String {
        let purpose = "Der Coach erklärt damit auch kniffligere Stellungen und beantwortet deine Fragen."
        return switch access {
        case .invitation: "\(purpose) Der Einladungscode ersetzt ein eigenes Konto, die Zahl der Antworten am Tag ist begrenzt."
        case .claude: "\(purpose) Dein Schlüssel bleibt auf diesem Gerät, Anfragen rechnet Anthropic über dein Konto ab."
        }
    }

    private func connect() {
        let access = offered
        problem = nil
        Task {
            do {
                try await model.coachAccount.connect(access, secret: secret)
                secret = ""
            } catch CoachError.invalidKey {
                problem = "Dieser Code ist nicht gültig. Prüfe ihn und versuch es noch einmal."
            } catch let error as CoachError {
                problem = error.text
            } catch {
                problem = "Das Verbinden hat nicht geklappt. Versuch es noch einmal."
            }
        }
    }

    private func disconnect() {
        do {
            try model.coachAccount.disconnect()
            problem = nil
        } catch {
            problem = "Das Trennen hat nicht geklappt. Versuch es noch einmal."
        }
    }
}

/// Gerüst jeder Einstellungsseite.
private struct SettingsPage<Picture: View, Content: View>: View {
    var title: String
    var titleSize = NavigationBarItem.TitleDisplayMode.inline
    var showsPicture = true
    /// Zeigt ohne eigene Fläche, worum es auf der Seite geht.
    @ViewBuilder var picture: Picture
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            if showsPicture, Picture.self != EmptyView.self {
                Section { picture.foregroundStyle(Color.ink).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            }
            Group { content }.listRowBackground(Color.surface)
        }
        .animation(.page, value: showsPicture)
            .scrollContentBackground(.hidden)
            .screen()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(titleSize)
    }
}

extension SettingsPage where Picture == EmptyView {
    init(title: String, titleSize: NavigationBarItem.TitleDisplayMode = .inline, @ViewBuilder content: () -> Content) {
        self.init(title: title, titleSize: titleSize, picture: { EmptyView() }, content: content)
    }
}

/// Worum es in einer Zeile geht, davor ein leises Zeichen im Stil von `GameMark`. Die Texte aller Zeilen beginnen untereinander.
private struct SettingsLabel: View {
    var title: String
    var detail: String?
    var icon: Image?

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, detail: String? = nil, icon: Image?) {
        self.title = title
        self.detail = detail
        self.icon = icon
    }

    init(_ title: String, detail: String? = nil, symbol: String?) { self.init(title, detail: detail, icon: symbol.map { Image(systemName: $0) }) }

    var body: some View {
        HStack(spacing: 12) {
            // Bei sehr großer Schrift zählt die Breite für die Wörter.
            if let icon, !typeSize.isAccessibilitySize {
                icon.font(.system(size: size * 0.67)).foregroundStyle(Color.inkMuted).frame(width: size, height: size).accessibilityHidden(true)
            }
            RowLabel(title: title, detail: detail)
        }
    }
}

/// Schalter in einem Formular, das seinen Zeilen schon Abstand gibt.
private struct SettingsToggle: View {
    var title: String
    var detail: String?
    var symbol: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { SettingsLabel(title, detail: detail, symbol: symbol) }
            .accessibilityLabel(title)
            .accessibilityHint(detail ?? "")
    }
}

/// Eine von wenigen Möglichkeiten, jede mit einem Satz dazu.
private struct SettingsChoice<Value: Hashable>: View {
    var title: String
    var options: [Value]
    @Binding var selection: Value
    var text: (Value) -> (title: String, detail: String)

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(text(item).title)
                    Text(text(item).detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                }
                .tag(item)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// Links, worum es geht, rechts die Aktion mit einem Wort.
private struct SettingsEntry<Action: View>: View {
    var title: String
    var detail: String?
    var symbol: String?
    @ViewBuilder var action: Action

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            SettingsLabel(title, detail: detail, symbol: symbol).frame(maxWidth: .infinity, alignment: .leading)
            action.buttonStyle(.compact).fixedSize()
        }
    }
}

private struct SettingsHeader: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View { Text(title).font(.headline).foregroundStyle(Color.ink).textCase(nil) }
}

private struct SettingsNote: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(Color.inkMuted) }
}

/// Lässt das Brett einmal durchleuchten, damit man LEDs und Ton prüfen kann.
struct BoardTestButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.hub.isTesting ? "Test läuft" : "LEDs und Ton testen") { model.hub.runSelfTest() }
            .disabled(model.hub.isTesting)
    }
}

/// Ein Maia-Modell mit Laden, Fortschritt und Löschen.
struct ModelRow: View {
    var item: MaiaModel
    var showsSize = false

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                if showsSize, model.library.state(item) != .ready { Text(item.sizeText).font(.subheadline).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            switch model.library.state(item) {
            case .ready where item == .small: EmptyView()
            case .ready: Button("Löschen") { model.deleteModel(item) }
            case .loading(let progress):
                Button("\(Int(progress * 100)) %") { model.library.cancel(item) }.monospacedDigit().accessibilityHint("Bricht den Download ab")
            case .missing: Button("Laden") { model.library.download(item) }
            case .failed: Button("Erneut laden") { model.library.download(item) }
            }
        }
        .buttonStyle(.compact)
    }
}

struct LicensesView: View {
    private static let items: [(name: String, license: String, url: String)] = [
        ("Stockfish", "GPL-3.0", "https://github.com/official-stockfish/Stockfish"),
        ("StockfishEmbedded", "GPL-3.0", "https://github.com/Trickfest/StockfishEmbedded"),
        ("Maia-3", "AGPL-3.0", "https://github.com/CSSLab/maia3"),
        ("MaiaEmbedded", "AGPL-3.0", "https://github.com/Trickfest/MaiaEmbedded"),
        ("ONNX Runtime", "MIT", "https://github.com/microsoft/onnxruntime"),
        ("ChessKit", "MIT", "https://github.com/chesskit-app/chesskit-swift"),
        ("EasyLinkSwiftSDK", "MIT", "https://github.com/NSStudent/EasyLinkSwiftSDK"),
        ("chessnut-rust", "GPL-3.0", "https://crates.io/crates/chessnut-rust"),
        ("Figuren von Colin M. L. Burnett", "GPL-2.0+", "https://github.com/lichess-org/lila"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.items, id: \.name) { item in
                    if let url = URL(string: item.url) {
                        Link(destination: url) { LabeledContent(item.name, value: item.license) }
                    }
                }
            } footer: {
                Text("Diese App ist freie Software unter der GPL-3.0. Quelltext: github.com/juwues/chessnut-companion").foregroundStyle(Color.inkMuted)
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Lizenzen")
        .navigationBarTitleDisplayMode(.inline)
    }
}
