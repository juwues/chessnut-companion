import Coach
import EngineKit
import PlaySession
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(title: "Einstellungen", titleSize: .large) {
            Section { ProfileLink() }

            Section {
                NavigationLink(value: Route.boardSettings) {
                    LabeledContent {
                        // Ohne Brett steht hier nichts: „Nicht verbunden“ passt auf kleinen iPhones nicht daneben.
                        if model.hub.state.isConnected { ConnectedLabel("Verbunden") }
                    } label: {
                        SettingsLabel("Bluetooth-Schachbrett", icon: Image(.physicalBoard))
                    }
                }
                NavigationLink(value: Route.opponentSettings) { SettingsLabel("Computer-Gegner", symbol: GameKind.computer.symbol) }
                NavigationLink(value: Route.coachSettings) { SettingsLabel("Coach", isJess: true) }
            }

            Section {
                Picker(selection: $settings.readAloud) {
                    ForEach(ReadAloud.all.choices, id: \.self) { Text($0.title()).tag($0) }
                } label: { SettingsLabel("Ansagen", symbol: "speaker.wave.2") }
                .tint(Color.inkMuted)
                SettingsToggle(title: "Klänge", detail: "Zu Zügen, Hinweisen, Aufgaben und Siegen", symbol: "music.note", isOn: $settings.playsSounds)
            } footer: {
                SettingsNote("Ansagen nennen während der Partie die Züge deines Gegners und die Hinweise vom Coach, auch wenn das Gerät stummgeschaltet ist. Klänge sind dann aus.")
            }

            Section {
                Picker(selection: $settings.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: { SettingsLabel("Darstellung", symbol: "circle.lefthalf.filled") }
                .tint(Color.inkMuted)
                NavigationLink(value: Route.boardStyle) {
                    LabeledContent { Text(model.boardStyle.title) } label: { SettingsLabel("Brettdesign", icon: Image(.screenBoard)) }
                }
                NavigationLink(value: Route.news) {
                    LabeledContent {
                        if let version = Bundle.main.version { Text("Version \(version)") }
                    } label: { SettingsLabel("Neuerungen", symbol: "newspaper") }
                }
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
        SettingsPage(title: "Bluetooth-Schachbrett") {
            // Wie im Fenster, das es sucht: Farbe hat es erst verbunden, dann steht darauf, was wirklich darauf steht.
            TableBoard(placement: live ?? .start)
                .saturation(live == nil ? 0 : 1)
                .frame(width: 240)
                // Die Zeile der Liste schneidet an ihrer Kante ab, auch den Schatten des Bretts.
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .animation(.page, value: live == nil)
                .accessibilityHidden(true)
        } content: {
            Section {
                if model.hub.boardName != nil {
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
                    SettingsEntry(title: "Nicht verbunden") { ConnectBoardButton() }
                }
            } footer: {
                if let note = model.hub.returnNote {
                    SettingsNote(note)
                } else if model.hub.model?.isBeta == true {
                    SettingsNote("Beta: nach den Angaben des Herstellers eingebaut, aber von uns noch nicht am echten Brett geprüft.")
                }
            }

            Section {
                SettingsToggle(title: "Zielfelder leuchten lassen", detail: "Sobald du eine Figur anhebst", isOn: $settings.showsLegalTargets)
                SettingsToggle(title: "Gegnerzug blinken lassen", detail: "Bis du ihn auf dem Brett nachgezogen hast", isOn: $settings.blinksOpponentMove)
                if model.hub.model?.hasTones != false {
                    SettingsToggle(title: "Töne am Brett", detail: "Beim Gegnerzug und wenn eine Figur falsch steht oder beim Aufstellen übrig ist", isOn: $settings.playsBoardTones)
                }
            }
        }
    }

    @ViewBuilder private var connectedActions: some View {
        if model.hub.isReconnecting {
            Button("Verbinden abbrechen") { model.disconnectBoard() }
        } else {
            if model.hub.offersCheck {
                Button("Brett prüfen") { model.boardCheck = BoardCheck(hub: model.hub) }
            } else {
                BoardTestButton()
            }
            Button("Trennen") { model.disconnectBoard() }
        }
    }
}

/// Wie Computergegner spielen. Die Spielweise wählt Engine und Tempo, was darunter steht, passt sie an.
struct OpponentSettingsView: View {
    @Environment(AppModel.self) private var model

    /// Was Zeilen kommen und gehen lässt.
    private struct Rows: Equatable {
        var engine: OpponentChoice.Engine
        var missing: MaiaModel?
        var loaded: [MaiaModel]
    }

    var body: some View {
        @Bindable var settings = model.settings
        let engine = settings.opponentChoice.engine, missing = model.missingModel
        // Das kleine gehört zur App und lässt sich nicht löschen.
        let loaded = MaiaModel.allCases.filter { $0 != .small && model.library.state($0) == .ready }
        SettingsPage(title: "Computer-Gegner") {
            Section {
                SettingsChoice(title: "Spielweise", options: OpponentChoice.Engine.allCases, selection: Binding { engine } set: { model.settings.prefer($0) }) {
                    // Die gewählte sagt, was gerade gilt, die andere, was sie mitbringt.
                    ($0.title, $0.detail($0 == engine ? settings.opponentPace : $0.usualPace))
                }
            } header: { SettingsHeader("Spielweise") } footer: {
                SettingsNote(settings.opponentChoice.isTooStrong ? settings.opponentChoice.tooStrongText
                    : "Die Vorauswahl für neue Partien. Dahinter stecken die Engines Maia 3 und Stockfish. Bei Maia entspricht die Elo-Zahl der Wertung auf Lichess.")
            }

            Section {
                ChoiceRow(title: "Tempo", detail: settings.opponentPace.detail, options: OpponentPace.allCases, selection: $settings.opponentPace) { $0.title }
                    .inForm()
                // Bei Stockfish bewirkt es nichts. Nur ein laufender Download bleibt zu sehen.
                if engine == .maia || missing != nil {
                    modelPicker(missing ?? settings.opponentChoice.maiaModel)
                    if let missing { MissingModelRow(item: missing, current: settings.opponentChoice.maiaModel) }
                }
            } header: { SettingsHeader("Anpassen") }

            if !loaded.isEmpty {
                Section {
                    ForEach(loaded, id: \.self) { item in
                        SettingsEntry(title: item.title, detail: [item.size, item == settings.opponentChoice.maiaModel ? "gerade gewählt" : nil].compactMap { $0 }.joined(separator: ", ")) {
                            Button("Löschen") { model.deleteModel(item) }.accessibilityLabel("Modell \(item.title) löschen")
                        }
                    }
                } header: { SettingsHeader("Geladene Maia-Modelle") }
            }
        }
        .animation(.page, value: Rows(engine: engine, missing: missing, loaded: loaded))
        .onChange(of: engine) { model.dropModelOffer() }
        .onDisappear { model.dropModelOffer() }
    }

    /// Auch was noch fehlt, lässt sich wählen. Geladen wird erst, wer das Angebot darunter annimmt.
    private func modelPicker(_ chosen: MaiaModel) -> some View {
        ChoiceRow(title: "Maia-Modell", detail: chosen.detail, options: MaiaModel.allCases, selection: Binding { chosen } set: { model.chooseModel($0) }) {
            $0.title
        } menuTitle: { item in
            let size = model.library.state(item) == .ready ? nil : item.size
            return size.map { "\(item.title) – \($0)" } ?? item.title
        }
        .inForm()
    }
}

private extension ChoiceRow {
    /// Ein Formular gibt seinen Zeilen schon Abstand, den eigenen braucht sie dort nicht. Anders als die Zeile von iOS hält sie den Wert immer rechts.
    func inForm() -> some View { padding(.vertical, -10) }
}

/// Das gewählte Modell fehlt noch: gleich laden, mit Fortschritt und Abbrechen.
private struct MissingModelRow: View {
    var item: MaiaModel
    /// Spielt, bis es da ist.
    var current: MaiaModel

    @Environment(AppModel.self) private var model

    private var isFailed: Bool { model.library.state(item) == .failed }
    private var progress: Double? { if case .loading(let share) = model.library.state(item) { share } else { nil } }

    var body: some View {
        SettingsEntry(title: isFailed ? "Laden hat nicht geklappt" : progress == nil ? "Noch nicht geladen" : "Wird geladen",
                      detail: (isFailed ? "Versuch es noch einmal." : item.size.map { "Einmalig \($0)." } ?? "Einmaliger Download.")
                          + " Bis dahin gilt „\(current.title)“.") {
            DownloadButton(name: "Modell \(item.title)", title: isFailed ? "Erneut laden" : "Laden", progress: progress) {
                model.library.download(item)
            } cancel: {
                model.library.cancel(item)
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

            // Ohne einen Weg zum Freischalten gibt es kein Paket, und nichts ist gesperrt.
            if let offer = model.package.offer {
                Section {
                    if model.package.isUnlocked {
                        SettingsLabel("Freigeschaltet", symbol: "checkmark")
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            RowLabel(title: "Frag, so viel du magst",
                                     detail: "Beliebig oft nachfragen, dazu weitere Brettdesigns." + (offer == .purchase ? " Einmal zahlen, kein Abo." : ""))
                            PackagePill(occasion: .settings)
                        }
                        .padding(.vertical, 4)
                    }
                } header: { SettingsHeader("Zusatzpaket") }
            }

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
                            .waiting(account.isConnecting)
                            .disabled(!canConnect)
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

    /// Jess stellt sich vor und sagt, was in der Partie von Jess zu hören ist. Der Schalter darunter ändert nur diesen Satz.
    private func introduction(isLive: Bool) -> some View {
        CoachBubble(style: .portrait, title: "Hi, ich bin dein Coach", castsShadow: false, isLively: true) {
            Text(isLive ? "In der Partie klinge ich zum Beispiel so: „Deine Dame steht jetzt ungeschützt, der Läufer kann sie schlagen.“"
                : "In der Partie warte ich, bis du mich fragst. Nach der Partie gehe ich sie gern mit dir durch.")
                .fixedSize(horizontal: false, vertical: true)
                .id(isLive)
                .transition(.swap)
        }
        .animation(.page, value: isLive)
        // Die Ohren ragen über den Kreis hinaus, mit geneigtem Kopf bis zu 17 Punkt. Was über die Zeile reicht, schneidet die Liste ab.
        .padding(.top, 24)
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
        let purpose = "Dein Coach erklärt damit auch kniffligere Stellungen und beantwortet deine Fragen."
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
struct SettingsPage<Picture: View, Content: View>: View {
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
struct SettingsLabel: View {
    var title: String
    var detail: String?
    var icon: Image?
    /// Vorn steht das Gesicht von Jess statt eines Symbols.
    var isJess = false

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, detail: String? = nil, icon: Image?) {
        self.title = title
        self.detail = detail
        self.icon = icon
    }

    init(_ title: String, isJess: Bool) {
        self.title = title
        self.isJess = isJess
    }

    init(_ title: String, detail: String? = nil, symbol: String?) { self.init(title, detail: detail, icon: symbol.map { Image(systemName: $0) }) }

    var body: some View {
        HStack(spacing: 12) {
            // Bei sehr großer Schrift zählt die Breite für die Wörter.
            if isJess, !typeSize.isAccessibilitySize { JessMark(size: size) }
            if let icon, !typeSize.isAccessibilitySize {
                icon.font(.system(size: size * 0.67)).foregroundStyle(Color.inkMuted).frame(width: size, height: size).accessibilityHidden(true)
            }
            RowLabel(title: title, detail: detail)
        }
    }
}

/// Schalter in einem Formular, das seinen Zeilen schon Abstand gibt.
struct SettingsToggle: View {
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
                    Text(text(item).detail).font(.subheadline).foregroundStyle(Color.inkMuted).unhyphenated()
                }
                .tag(item)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// Links, worum es geht, rechts die Aktion mit einem Wort.
struct SettingsEntry<Action: View>: View {
    var title: String
    var detail: String?
    var icon: Image?
    var action: Action

    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, detail: String? = nil, icon: Image? = nil, @ViewBuilder action: () -> Action) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.action = action()
    }

    init(title: String, detail: String? = nil, symbol: String, @ViewBuilder action: () -> Action) {
        self.init(title: title, detail: detail, icon: Image(systemName: symbol), action: action)
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            SettingsLabel(title, detail: detail, icon: icon).frame(maxWidth: .infinity, alignment: .leading)
            action.buttonStyle(.compact).fixedSize()
        }
    }
}

struct SettingsHeader: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View { Text(title).font(.headline).foregroundStyle(Color.ink).textCase(nil) }
}

struct SettingsNote: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(Color.inkMuted) }
}

/// Lässt das Brett einmal durchleuchten, damit man LEDs und Ton prüfen kann.
struct BoardTestButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.hub.isTesting ? "Test läuft" : "LEDs und Ton testen") { model.hub.runSelfTest() }
            .waiting(model.hub.isTesting)
    }
}
