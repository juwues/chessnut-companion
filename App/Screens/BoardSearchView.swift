import BoardLink
import ChessDomain
import PlaySession
import SwiftUI

extension EnvironmentValues {
    /// Auf `true` gesetzt öffnet sich das Fenster „Bluetooth-Schachbrett“.
    @Entry var isSearchingBoard: Binding<Bool> = .constant(false)
}

extension View {
    /// Zeigt hier das Fenster „Bluetooth-Schachbrett“. Gehört an die Wurzel und an jedes Fenster mit einem Knopf dafür,
    /// denn über einem offenen Fenster kann nur dieses selbst das nächste öffnen.
    /// `resumes`: nur an der Wurzel. Beim Erlauben von Bluetooth in den Einstellungen beendet iOS die App, danach geht es hier weiter.
    func boardSearchWindow(resumes: Bool = false) -> some View { modifier(BoardSearchWindow(resumes: resumes)) }
}

private struct BoardSearchWindow: ViewModifier {
    var resumes: Bool
    @Environment(AppModel.self) private var model
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .environment(\.isSearchingBoard, $isShown)
            .sheet(isPresented: $isShown) { BoardSearchView(search: model.makeBoardSearch()) }
            .onAppear {
                guard resumes, model.settings.resumesBoardSearch else { return }
                model.settings.resumesBoardSearch = false
                isShown = ChessnutBluetoothBoard.isAllowed || ProcessInfo.processInfo.arguments.contains("-demo")
            }
    }
}

/// Klein, aber überall gleich zu finden: Das Bluetooth-Zeichen sagt, dass es um ein Gerät geht, alles Weitere das Fenster dahinter.
struct ConnectBoardButton: View {
    /// Aus, wo das Zeichen genügt. Dazu gehört `CompactButtonStyle(isRound: true)`.
    var showsWord = true

    @Environment(\.isSearchingBoard) private var isSearching
    @ScaledMetric(relativeTo: .subheadline) private var spacing: CGFloat = 8

    var body: some View {
        Button { isSearching.wrappedValue = true } label: {
            HStack(spacing: spacing) {
                AddBoardSign()
                if showsWord { Text("Verbinden").fixedSize().transition(.opacity) }
            }
        }
        .accessibilityLabel("Bluetooth-Schachbrett verbinden")
        .accessibilityInputLabels(["Verbinden", "Bluetooth", "Bluetooth-Schachbrett verbinden"])
    }
}

/// Das Bluetooth-Zeichen mit einem Plus, gebaut wie Apples Symbole dieser Art. Blau sähe es aus, als wäre schon ein Brett verbunden,
/// und nur grau, als wäre Bluetooth aus.
private struct AddBoardSign: View {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 20

    var body: some View {
        let plus = CGSize(width: size * 0.455, height: size * 0.37)
        Image(.bluetoothSign).resizable()
            .foregroundStyle(Color.inkMuted)
            .frame(width: size, height: size)
            // Rund um das Plus bleibt eine Lücke, sonst liefen beide ineinander.
            .overlay { Circle().frame(width: size * 0.63, height: size * 0.63).offset(plus).blendMode(.destinationOut) }
            .compositingGroup()
            .overlay { Image(systemName: "plus").resizable().fontWeight(.heavy).frame(width: size * 0.44, height: size * 0.44).offset(plus) }
            // Beide zusammen stehen in der Mitte.
            .offset(x: size * -0.075, y: size * -0.05)
            .frame(width: size * 1.1, height: size)
    }
}

extension Color {
    /// Das eigene Blau des Bluetooth-Zeichens, hell und dunkel gleich.
    fileprivate static let bluetooth = Color(red: 0, green: 0x82 / 255, blue: 0xFC / 255)
}

extension BoardHub {
    /// Wie es nach einem Abbruch weitergeht.
    var returnNote: String? {
        isReconnecting ? "Verbindet sich von selbst, sobald das Brett an und in der Nähe ist." : nil
    }
}

/// Der Status des Bretts ist zugleich der Weg, es zu trennen oder nach einem Abbruch nicht länger darauf zu warten.
/// Antippen öffnet erst das Menü, damit sich nichts aus Versehen trennt.
struct ConnectedBoardMenu<Label: View>: View {
    var name: String
    /// Was das Trennen hier bedeutet: Vor einer Partie geht es in der App weiter, sonst zählt, dass nichts verloren ist.
    var note = "Kann jederzeit wieder verbunden werden"
    @ViewBuilder var label: Label

    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Section(model.hub.returnNote ?? name) {
                Button { model.disconnectBoard() } label: {
                    Text(model.hub.isReconnecting ? "Verbinden abbrechen" : "Brett trennen")
                    Text(note)
                }
            }
        } label: { label }
            .menuStyle(.button)
            .buttonStyle(PressStyle())
    }
}

/// Zeile in `OptionList`: Mancher denkt erst beim Einrichten der Partie an sein Brett.
struct BoardRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isSearchingBoard) private var isSearching
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let name = model.hub.boardName {
            let isReconnecting = model.hub.isReconnecting
            ConnectedBoardMenu(name: name, note: "und in der App spielen") {
                if isReconnecting, !typeSize.isAccessibilitySize {
                    reconnectingLine
                } else {
                    line {
                        HStack(spacing: 6) {
                            if isReconnecting { ConnectedLabel.reconnecting } else { ConnectedLabel("Verbunden") }
                            MenuChevron()
                        }
                        .foregroundStyle(Color.inkMuted)
                    }
                }
            }
            .accessibilityLabel("Bluetooth-Schachbrett, \(name) \(isReconnecting ? "wird wieder verbunden" : "verbunden")")
        } else {
            Button { isSearching.wrappedValue = true } label: { line { Text("Verbinden").foregroundStyle(Color.action) } }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Bluetooth-Schachbrett verbinden")
        }
    }

    /// „Wird wieder verbunden“ passt auf keinem iPhone daneben. Darunter bleibt die Zeile so hoch wie sonst.
    private var reconnectingLine: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Bluetooth-Schachbrett").foregroundStyle(Color.ink)
                ConnectedLabel.reconnecting.font(.subheadline)
            }
            Spacer(minLength: 0)
            MenuChevron()
        }
        .foregroundStyle(Color.inkMuted)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func line(@ViewBuilder value: () -> some View) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Text("Bluetooth-Schachbrett").foregroundStyle(Color.ink)
            if !isLarge { Spacer(minLength: 12) }
            value()
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Punkt vor dem Text: Das Brett oder das andere Gerät ist gerade verbunden, voll, halb oder als leerer Ring. Das Häkchen bleibt dem
/// Moment vorbehalten, in dem das Verbinden geklappt hat.
struct ConnectedLabel: View {
    enum Strength { case full, half, none }

    /// Die Verbindung zum Brett ist abgebrochen, die App stellt sie von selbst wieder her.
    static var reconnecting: ConnectedLabel { ConnectedLabel("Wird wieder verbunden", strength: .none) }

    var text: String
    var strength: Strength
    @ScaledMetric private var size: CGFloat = 9

    init(_ text: String, strength: Strength = .full) {
        self.text = text
        self.strength = strength
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            dot
                .frame(width: size, height: size)
                // Mittig zur ersten Zeile, auch wenn der Text bei großer Schrift umbricht.
                .alignmentGuide(.firstTextBaseline) { $0.height * 1.15 }
                .accessibilityHidden(true)
            Text(text)
        }
    }

    @ViewBuilder private var dot: some View {
        switch strength {
        case .full: Circle().fill(Color.good)
        case .half:
            Circle().strokeBorder(Color.good, lineWidth: 1.5)
                .overlay { Circle().fill(Color.good).mask(alignment: .leading) { Rectangle().frame(width: size / 2) } }
        case .none: Circle().strokeBorder(Color.inkMuted, lineWidth: 1.5)
        }
    }
}

/// Sucht, solange es offen ist, und schließt sich, sobald das Brett verbunden ist.
struct BoardSearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var search: BoardSearch
    @State private var check: BoardCheck?
    /// Nur beim ersten Verbinden eines Bretts, das noch Beta ist. Danach steht die Prüfung in den Einstellungen.
    @State private var offersCheck = false

    init(search: BoardSearch) { _search = State(initialValue: search) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SearchPicture(phase: search.phase, placement: model.hub.livePlacement)
                    VStack(alignment: .leading, spacing: 24) {
                        WindowMessage(title, text)
                        if !tips.isEmpty { WindowTips(tips: tips) }
                        if search.phase == .unauthorized {
                            Text("Das Brett ist optional. Spielen kannst du jederzeit auch ohne.").foregroundStyle(Color.inkMuted)
                        }
                    }
                    .id(search.phase)
                    .transition(.swap)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
            .safeAreaBar(edge: .bottom, spacing: 0) { action }
            .navigationDestination(isPresented: Binding { check != nil } set: { if !$0 { check = nil } }) {
                if let check { BoardCheckView(check: check, isPage: true) { dismiss() } }
            }
            .navigationTitle("Bluetooth-Schachbrett")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
            }
            .animation(.page, value: search.phase)
            .animation(.page, value: offersCheck)
        }
        .onAppear { search.start() }
        .onDisappear {
            search.stop()
            model.settings.resumesBoardSearch = false
        }
        .onChange(of: search.phase) { _, _ in AccessibilityNotification.Announcement(title).post() }
        .task(id: search.phase) {
            guard case .connected = search.phase else { return }
            // Verbindet sich von jetzt an auch bei jedem Start der App.
            model.settings.remembersBoard = true
            if let board = model.hub.model, model.hub.offersCheck, !model.settings.metBoards.contains(board) {
                offersCheck = true
                model.settings.metBoards.insert(board)
                return
            }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { dismiss() }
        }
        .sensoryFeedback(trigger: search.phase) { _, phase in
            switch phase {
            case .connected: .success
            case .notFound: .warning
            case .searching, .bluetoothOff, .unauthorized: nil
            }
        }
    }

    private var title: String {
        switch search.phase {
        case .searching: "Brett wird gesucht"
        case .bluetoothOff: "Bluetooth ist aus"
        case .unauthorized: "Dein Brett braucht Bluetooth"
        case .notFound: "Kein Brett gefunden"
        case .connected(let name): "\(name) ist verbunden"
        }
    }

    private var text: String {
        switch search.phase {
        case .searching:
            isClockRunningOnline ? "Die App sucht es über Bluetooth. Danach stellst du die Figuren auf, deine Uhr läuft dabei weiter."
                : "Die App sucht es über Bluetooth. Leg dein Gerät neben das Brett, meist dauert es nur ein paar Sekunden."
        case .bluetoothOff: "Schalte es im Kontrollzentrum ein, dann geht die Suche von selbst weiter."
        case .unauthorized: "Darüber sieht die App deine Züge und zeigt dir die des Gegners."
        case .notFound: "Prüf diese beiden Dinge und such dann noch einmal."
        // Den Akku meldet das Brett erst etwas später, der Text soll in der kurzen Zeit nicht mehr wechseln.
        case .connected where offersCheck: "Dieses Brett ist in der App noch Beta: eingebaut nach den Angaben des Herstellers, aber von uns noch nicht am echten Brett geprüft. Ob bei dir alles stimmt, siehst du in einer Minute."
        case .connected: "Du kannst jetzt darauf spielen."
        }
    }

    private var isClockRunningOnline: Bool {
        guard let session = model.session, model.path.last == .game else { return false }
        return session.online != nil && !session.game.moves.isEmpty && !session.isEnded
    }

    /// Nach der Kurzanleitung des Chessnut Go: Ohne Verbindung geht Bluetooth am Brett nach einer Minute aus, obwohl es eingeschaltet bleibt.
    private var tips: [WindowTip] {
        switch search.phase {
        case .searching: [
            WindowTip(symbol: "power", text: "Schalte das Brett ein: Halte die Einschalttaste etwa drei Sekunden gedrückt."),
            WindowTip(symbol: "light.max", text: "Am Brett blinkt ein blaues Licht. Wenn nicht, drück die Taste noch einmal kurz."),
        ]
        case .notFound: [
            WindowTip(symbol: "light.max", text: "Blinkt das blaue Licht am Brett nicht mehr? Dann drück kurz die Einschalttaste."),
            WindowTip(symbol: "ipad.and.iphone", text: "Hängt das Brett noch an einer anderen App? Dann schalte es aus und wieder ein."),
        ]
        // iOS fragt nur ein einziges Mal. Danach führt der Weg allein über die Einstellungen.
        case .unauthorized: [
            WindowTip(symbol: "gearshape", text: "Öffne die Einstellungen und schalte Bluetooth ein."),
            WindowTip(symbol: "magnifyingglass", text: "Danach geht die Suche weiter."),
        ]
        case .bluetoothOff, .connected: []
        }
    }

    @ViewBuilder private var action: some View {
        switch search.phase {
        case .notFound: Button("Noch einmal suchen") { search.start() }.windowAction()
        case .unauthorized:
            VStack(spacing: 8) {
                Button("Einstellungen öffnen") {
                    model.settings.resumesBoardSearch = true
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.primary)
                Button("Ohne Brett weiter") { dismiss() }.buttonStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bottomBar()
        case .connected where offersCheck:
            VStack(spacing: 8) {
                Button("Brett prüfen") { check = BoardCheck(hub: model.hub) }.buttonStyle(.primary)
                Button("Ohne Prüfung spielen") { dismiss() }.buttonStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bottomBar()
        case .searching, .bluetoothOff, .connected: EmptyView()
        }
    }
}

/// Grau und mit Kreisen, solange gesucht wird. Verbunden bekommt das Brett Farbe und zeigt, was wirklich darauf steht.
private struct SearchPicture: View {
    var phase: BoardSearch.Phase
    /// Kommt erst kurz nach dem Verbinden.
    var placement: Placement?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let signOff = Color(red: 0x7A / 255, green: 0x76 / 255, blue: 0x6E / 255)
    private static let signGround = Color(red: 0xE1 / 255, green: 0xDE / 255, blue: 0xD7 / 255)

    private var isFound: Bool { if case .connected = phase { true } else { false } }
    private var shown: Placement? { isFound ? placement : nil }

    private var isDimmed: Bool {
        switch phase {
        case .searching, .connected: false
        case .bluetoothOff, .unauthorized, .notFound: true
        }
    }

    /// Mit Erklärung, Schritten und zwei Knöpfen wäre es auf kleinen Geräten sonst zu voll.
    private var isSmall: Bool { phase == .unauthorized }

    var body: some View {
        let isConnected = shown != nil
        ZStack {
            TableBoard(placement: shown ?? .start).frame(width: 290).id(isConnected).zIndex(isConnected ? 1 : 0).transition(.page)
        }
        .saturation(isConnected ? 1 : 0)
        .opacity(isDimmed ? 0.5 : 1)
        .animation(.page, value: isConnected)
        .overlay {
            ZStack {
                if isFound {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.ground, Color.good)
                        .font(.system(size: 38, weight: .semibold))
                        .background(Color.ground, in: Circle().inset(by: -4))
                        .transition(reduceMotion ? AnyTransition.opacity : .scale(scale: 0.6).combined(with: .opacity))
                } else {
                    // Das Zeichen, das jeder aus den Einstellungen kennt, in seinem eigenen Blau. Der helle Kreis ist deshalb auch im Dunkeln hell.
                    Image(.bluetoothSign).resizable()
                        .frame(width: 27, height: 27)
                        .foregroundStyle(isDimmed ? Self.signOff : .bluetooth)
                        .frame(width: 42, height: 42)
                        .background(Self.signGround, in: .circle)
                        .background(Color.ground, in: Circle().inset(by: -4))
                        .transition(.opacity)
                }
            }
            // Vorn rechts auf dem Rand des Bretts: erst, worüber gesucht wird, dann das Häkchen. Außen verschoben, damit es an seinem Platz wächst.
            .offset(x: 100, y: 46)
        }
        .background { if phase == .searching { SearchCircles().transition(.opacity) } }
        .scaleEffect(isSmall ? 0.78 : 1)
        .frame(height: isSmall ? 176 : nil)
        .frame(maxWidth: .infinity, minHeight: isSmall ? nil : 240)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Konzentrische Kreise auf dem Tisch, die unter dem Brett hervorkommen und nach außen verblassen.
private struct SearchCircles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate / 6
            ZStack {
                ForEach(0..<3) { index in
                    let share = Double(index) / 3
                    circle(reduceMotion ? 0.2 + share : (time + share).truncatingRemainder(dividingBy: 1))
                }
            }
        }
    }

    private func circle(_ progress: Double) -> some View {
        let width = 2 * (120 + 85 * progress)
        return Ellipse()
            .stroke(Color.action, lineWidth: 1.25)
            .frame(width: width, height: width * TableGeometry.flatness)
            .opacity(0.35 * min(1, progress * 5) * pow(1 - progress, 1.3))
    }
}
