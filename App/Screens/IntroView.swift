import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Erst was die App kann, dann das Wichtigste zum Einrichten. Von dort geht es direkt in die erste Partie. Gezeigt in `pictureWindow`.
struct IntroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = Self.firstPage
    @State private var startsGame = false

    private static var firstPage: IntroPage {
        #if DEBUG
        return Demo.introPage ?? .title
        #else
        return .title
        #endif
    }

    /// Leiste unten ohne „Fertig“, das nur auf der letzten Seite dazukommt, und mit ihm.
    @State private var footerHeight: CGFloat = 104
    @State private var fullFooterHeight: CGFloat = 104
    /// „Fertig“ erscheint, wo eben noch „Weiter“ war. Wer schnell durchtippt, soll damit nicht aus Versehen schließen.
    @State private var acceptsDone = false

    /// Platz, den der schwebende Knopf oben rechts samt Abstand braucht.
    static func closeButtonHeight(_ typeSize: DynamicTypeSize) -> CGFloat { typeSize.isAccessibilitySize ? 76 : 56 }

    var body: some View {
        GeometryReader { proxy in
            TabView(selection: $page) {
                ForEach(IntroPage.allCases, id: \.self) { item in
                    Group {
                        if item == .setup { SetupPage(bottomInset: max(0, fullFooterHeight - footerHeight), close: close) } else {
                            PicturePage(title: item == .title ? nil : item.title, text: item.text, pictureHeight: pictureHeight(item, in: proxy.size), lightRises: item == .title,
                                        fixedStrip: typeSize.isAccessibilitySize ? Self.closeButtonHeight(typeSize) : nil) {
                                IntroPicture(page: item, isActive: page == item).padding(.top, typeSize.isAccessibilitySize ? Self.closeButtonHeight(typeSize) - 12 : 0)
                            } content: { content(of: item) }
                                .frame(maxHeight: .infinity, alignment: .top)
                        }
                    }
                    .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .overlay(alignment: .topTrailing) { closeButton.padding(.horizontal, 16).padding(.top, 8) }
        // Auf der letzten Seite wächst die Leiste über die Seiten statt sie zu stauchen, sonst schrumpften beim Blättern die Bilder.
        .padding(.bottom, footerHeight)
        .overlay(alignment: .bottom) { footer }
        .sensoryFeedback(.selection, trigger: page)
        // Erst wenn das Fenster ganz fort ist: Der Start der Partie hält kurz an, und bis dahin stünde sein Rest über der Startseite.
        .onDisappear { if startsGame { model.startUsualGame() } }
        .onChange(of: page) { _, page in if page == .coach { model.settings.knowsJess = true } }
    }

    /// Erst bekommt der Text, was er braucht, das Bild den Rest. Größer als nötig wird es kaum, sonst stünde über der Szene nur leerer Grund.
    /// Alle Karten nach dem Titel sind gleich hoch, damit das Bild beim Wischen nicht springt.
    private func pictureHeight(_ page: IntroPage, in size: CGSize) -> CGFloat {
        guard !typeSize.isAccessibilitySize else { return Self.closeButtonHeight(typeSize) + 170 }
        return min(max(size.height - (page == .title ? 215 : 358), size.height * 0.36), IntroPicture.height(of: page, width: size.width) + 40)
    }

    @ViewBuilder private func content(of page: IntroPage) -> some View {
        switch page {
        case .title: welcome
        case .board:
            FeatureRow("Dein Bluetooth-Schachbrett", "App und Chessnut Boards arbeiten reibungslos zusammen.") { FieldMark(Image(.physicalBoard), size: 27) }
            FeatureRow("Spiel direkt in der App", "Töne und Vibrationen machen auch das zu einem haptischen Erlebnis.", symbol: "iphone.radiowaves.left.and.right")
            FeatureRow("Jederzeit wechseln", "Fang am Brett an und spiele in der App weiter, oder umgekehrt.", symbol: "arrow.left.arrow.right")
        case .opponents:
            FeatureRow("Bewährte, offene Engines", "Dahinter steckt die großartige Arbeit an Stockfish und Maia.", symbol: "checkmark.seal")
            FeatureRow("Sie spielen so wie du", "Auf Wunsch auch menschlich, mit Fehlern und Zeit zum Nachdenken.", symbol: "person.fill")
            FeatureRow("Die Spielstärke wächst mit dir", "Wird es zu leicht, schlägt dein Coach dir eine höhere vor.", symbol: "chart.line.uptrend.xyaxis")
        case .coach:
            FeatureRow("Hilft dir im Spiel", "Auf Wunsch meldet sich Jess, um deine Züge zu verbessern.", note: "Optional", symbol: "text.bubble")
            FeatureRow("Bespricht deine Partien mit dir", "So lernst du aus den wichtigsten Zügen jeder Partie.", symbol: "magnifyingglass")
            FeatureRow("Funktioniert offline", "Jess läuft direkt auf deinem Gerät, auch unterwegs.", symbol: "wifi.slash")
        case .together:
            FeatureRow("Am echten Brett", "Ohne App gespielt? Hol die Partie später von deinem Brett.") { FieldMark(Image(.physicalBoard), size: 27) }
            FeatureRow("Gemeinsam in der App", "Ihr teilt euch ein Gerät und zieht abwechselnd.", symbol: "iphone")
            FeatureRow("Jeder am eigenen Gerät", "Im selben Raum, verbunden per QR-Code.") { FieldMark(Image(systemName: "iphone"), count: 2, size: 17) }
        case .lichess:
            FeatureRow("Online am echten Brett", "Tritt über Lichess gegen Freunde oder neue Gegner an.", symbol: "globe")
            FeatureRow("Gespielte Partien besprechen", "Jess gibt dir Tipps zu Partien, die du außerhalb der App gespielt hast.", symbol: "magnifyingglass")
            FeatureRow("Automatisch gesichert", "Was du in der App spielst, landet auch in deinem Lichess-Konto.", note: "Optional", symbol: "arrow.triangle.2.circlepath")
            signIn
        case .setup: EmptyView()
        }
    }

    /// Wer da spricht, wie die App heißt und was man davon hat.
    private var welcome: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        return VStack(alignment: .leading, spacing: 20) {
            layout {
                CoachFigure(size: 80)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Willkommen bei").font(.headline).accessibilityHidden(true)
                    Text(Bundle.main.appName).font(.brand(size: 38, relativeTo: .largeTitle)).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityLabel(IntroPage.title.title).accessibilityAddTraits(.isHeader)
                    Text(IntroPage.title.text).foregroundStyle(Color.inkMuted)
                }
            }
            Text("Spiele am echten Brett oder in der App und lerne mit jeder Partie dazu.")
        }
    }

    /// Freiwillig, geht auch später im Profil.
    private var signIn: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = model.lichess.name {
                Text("Angemeldet als \(name)").font(.subheadline)
            } else {
                Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden") { model.signInToLichess() }
                    .buttonStyle(.compact)
                    .waiting(model.lichess.isSigningIn)
                if let problem = model.lichess.problem { Text(problem.text).font(.subheadline) }
            }
        }
        // Unter den Texten der Zeilen darüber.
        .padding(.leading, typeSize.isAccessibilitySize ? 0 : 56)
        .padding(.top, -4)
    }

    /// Schließt nur. Auf der letzten Seite gibt es nichts mehr zu überspringen.
    private var closeButton: some View {
        Button(action: close) { SwitchingLabel(page.next != nil ? "Intro überspringen" : "Fertig") }
            .buttonStyle(CompactButtonStyle(isOnPicture: page.next != nil))
            // Die Breite springt mit dem Text, sonst stünde er kurz schief im Knopf.
            .animation(nil, value: page)
    }

    private func close() {
        // Wer beim ersten Mal die vorgewählte Stärke so stehen lässt, meint sie auch.
        let settings = model.settings
        if page == .setup, !settings.hasSeenIntro, settings.statedStrength == nil, let elo = settings.opponentChoice.wish { settings.state(strength: elo) }
        model.isShowingIntro = false
    }

    private var footer: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                PageDots(page: $page)
                Button {
                    if let next = page.next { withAnimation(reduceMotion ? nil : .page) { page = next } } else {
                        startsGame = true
                        // Gleich kommt die Partie, dahinter soll nichts mehr erscheinen.
                        model.arrival.finish()
                        close()
                    }
                } label: {
                    SwitchingLabel(page.next != nil ? "Weiter" : "Jetzt spielen")
                }
                .buttonStyle(.primary)
            }
            .padding(.vertical, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
            .zIndex(1)
            // Wer nicht sofort spielen will, muss den Ausgang nicht oben suchen. Bei sehr großer Schrift steht er am Ende der Seite, sonst bliebe kaum Platz für sie.
            if page.next == nil, !typeSize.isAccessibilitySize {
                Button("Fertig", action: close).buttonStyle(.secondary).padding(.top, -4).padding(.bottom, 12)
                    .allowsHitTesting(acceptsDone)
                    .transition(.opacity)
                    .task {
                        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                        acceptsDone = true
                    }
                    .onDisappear { acceptsDone = false }
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullFooterHeight = $0 }
        // Deckend: Das Fenster schwebt schon selbst, seine Seiten enden über den Knöpfen.
        .background { FooterGround() }
        .animation(reduceMotion ? nil : .page, value: page.next == nil)
    }
}

enum IntroPage: Int, CaseIterable {
    case title, board, opponents, coach, together, lichess, setup

    var next: IntroPage? { IntroPage(rawValue: rawValue + 1) }

    var title: String {
        switch self {
        case .title: "Willkommen bei \(Bundle.main.appName)"
        case .board: "Spiele, wo du magst"
        case .opponents: "Gegner, die zu dir passen"
        case .coach: "Jess, dein Smart Coach"
        case .together: "Zu zweit spielen"
        case .lichess: "Online spielen mit Lichess"
        case .setup: "Für dein erstes Spiel"
        }
    }

    var text: String {
        switch self {
        case .title: "Die Schach-App mit Coach"
        case .board: "Am Brett, in der App oder im Wechsel."
        case .opponents: "Vom Anfänger bis zum Turnierspieler ist alles dabei."
        case .coach: "Denkt mit, erklärt in Alltagssprache und gibt dir Tipps."
        case .together: "Spielt am selben Tisch oder fordert euch aus der Ferne heraus."
        case .lichess: "Kostenlos, mit Gegnern aus aller Welt."
        case .setup: "Alles lässt sich später ändern."
        }
    }
}

/// Beschriftung, die beim Blättern wechselt. Überblendet lägen beide kurz unleserlich übereinander.
private struct SwitchingLabel: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).contentTransition(.identity).transaction { $0.animation = nil } }
}

/// Wo man steht. Für VoiceOver ein einziges Element, mit dem sich blättern lässt.
private struct PageDots: View {
    @Binding var page: IntroPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ForEach(IntroPage.allCases, id: \.self) { item in
                Capsule()
                    .fill(item == page ? Color.ink : Color.outline)
                    .frame(width: item == page ? 20 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : .page, value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Seite \(page.rawValue + 1) von \(IntroPage.allCases.count)")
        .accessibilityAdjustableAction { direction in
            if let target = IntroPage(rawValue: page.rawValue + (direction == .increment ? 1 : -1)) { page = target }
        }
    }
}

// MARK: - Einrichten

/// Was die erste Partie besser macht. Nichts davon ist Pflicht.
private struct SetupPage: View {
    private static let levels: [(title: String, piece: PieceKind, elo: Int, effect: String)] = [
        ("Ich lerne noch", .pawn, 800, "Dein Gegner übersieht viel, dein Brett zeigt dir mögliche Züge."),
        ("Ab und zu", .knight, 1200, "Dein Gegner kennt Grundideen, übersieht aber einiges."),
        ("Regelmäßig", .rook, 1600, "Dein Gegner spielt solide und bestraft grobe Fehler."),
        ("Im Verein", .queen, 2000, "Dein Gegner plant voraus und nutzt auch kleine Fehler aus."),
    ]

    /// So viel verdeckt unten der zusätzliche Knopf.
    var bottomInset: CGFloat
    var close: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nur was diese Seite eingeschaltet hat, schaltet sie auch wieder aus.
    @State private var turnedOnTargets = false
    /// Wo der Finger den Griff des Reglers gerade hält.
    @State private var dragged: Double?

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            // So eng, dass die zweite Engine auf dem kleinsten iPhone unten noch hervorschaut. Sonst wirkt die Seite zu Ende.
            VStack(spacing: 16) {
                if typeSize.isAccessibilitySize { heading.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4) }
                VStack(spacing: 8) {
                    level
                    SetupPanel(text: Explanation.liveCoach) {
                        Toggle("Live-Coach", isOn: $settings.liveCoach).font(.headline)
                    }
                    engine
                }
                // Kommt oder geht ein Hinweis, rücken die Flächen darunter ruhig nach.
                .animation(reduceMotion ? nil : .page, value: isTooStrong)
                if typeSize.isAccessibilitySize { Button("Fertig", action: close).buttonStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            // So hoch ist der Auslauf der Leiste darüber.
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .safeAreaPadding(.bottom, bottomInset)
        .background(Color.ground)
        // Hier schwebt der Knopf oben rechts. Deckend wie die Leiste unten, sonst rollen Schalter und Texte unter ihm durch.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.ground
                .frame(height: typeSize.isAccessibilitySize ? IntroView.closeButtonHeight(typeSize) : 70)
                // Neben dem Knopf statt darunter, so ist mehr von den Einstellungen zu sehen.
                .overlay(alignment: .leading) { if !typeSize.isAccessibilitySize { heading.lineLimit(1).minimumScaleFactor(0.8).padding(.leading, 20).padding(.trailing, 116).padding(.top, 12) } }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16).offset(y: 16)
                }
                .allowsHitTesting(false)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(IntroPage.setup.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(IntroPage.setup.text).font(.subheadline).foregroundStyle(Color.inkMuted)
        }
    }

    /// Die Stufe, die der gewählten Stärke am nächsten liegt.
    private var levelIndex: Int {
        let wish = model.settings.opponentChoice.wish ?? Self.levels[Self.levels.count - 1].elo
        return Self.levels.indices.min { abs(Self.levels[$0].elo - wish) < abs(Self.levels[$1].elo - wish) } ?? 0
    }

    private var level: some View {
        let index = levelIndex
        return SetupPanel(title: "Wie spielst du bisher?") {
            HStack(alignment: .top, spacing: 12) {
                if !typeSize.isAccessibilitySize { PieceTile(piece: Piece(.white, Self.levels[index].piece), size: 44) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.levels[index].title).font(.title3.weight(.semibold))
                    ZStack(alignment: .topLeading) {
                        // Platz für den längsten Satz, damit der Regler beim Ziehen nicht springt.
                        ForEach(Self.levels, id: \.elo) { Text($0.effect).hidden() }
                        Text(Self.levels[index].effect)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
                }
            }
            // Vier Stufen, wer probiert, sieht sofort, was jede bedeutet. Ohne `step`: Damit bringt iOS womöglich eine eigene Vibration mit.
            // Der Griff folgt deshalb dem Finger und rückt erst beim Loslassen auf die Stufe.
            Slider(value: Binding { dragged ?? Double(levelIndex) } set: { dragged = $0; choose(Int($0.rounded())) },
                   in: 0...Double(Self.levels.count - 1),
                   onEditingChanged: { isDragging in if !isDragging { withAnimation(reduceMotion ? nil : .snappy) { dragged = nil } } })
                .tint(Color.active)
                .background { stops(upTo: index) }
                .padding(.bottom, -4)
                .accessibilityLabel("Wie spielst du bisher?")
                .accessibilityValue(Self.levels[index].title)
                .accessibilityAdjustableAction { direction in choose(index + (direction == .increment ? 1 : -1)) }
        }
    }

    /// Perlen auf der Schiene: Man sieht, wie viele Stufen es gibt, ohne zu ziehen.
    private func stops(upTo index: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Self.levels.indices, id: \.self) { stop in
                if stop > 0 { Spacer(minLength: 0) }
                Circle().fill(stop <= index ? Color.active : Color.outline).frame(width: 12, height: 12)
            }
        }
        // Der Griff bleibt mit seiner ganzen Breite auf der Schiene, seine Mitte beginnt deshalb weiter innen.
        .padding(.horizontal, 12.5)
    }

    /// Wer noch lernt, sieht am Brett auch, wohin eine Figur ziehen darf.
    private func choose(_ index: Int) {
        guard Self.levels.indices.contains(index), index != levelIndex else { return }
        let settings = model.settings
        settings.state(strength: Self.levels[index].elo)
        let isLearning = index == 0
        if isLearning, !settings.showsLegalTargets {
            turnedOnTargets = true
            settings.showsLegalTargets = true
        } else if !isLearning, turnedOnTargets {
            turnedOnTargets = false
            settings.showsLegalTargets = false
        }
    }

    /// Die Engine kann gar nicht so schwach spielen wie gewünscht. Zählt erst ab einer ganzen Stufe: „Ab und zu“ und die leichteste von Stockfish sind dieselbe.
    private var isTooStrong: Bool {
        let choice = model.settings.opponentChoice, least = choice.scale.elo.lowerBound
        return choice.wish.map { $0 < least && StrengthLevel(elo: $0) != StrengthLevel(elo: least) } ?? false
    }

    private var engine: some View {
        let choice = model.settings.opponentChoice
        return SetupPanel(title: "Wie soll dein Gegner spielen?", text: "Wähle zwischen 2 bewährten Schachengines.") {
            VStack(spacing: 8) {
                ForEach(OpponentChoice.Engine.allCases, id: \.self) { item in
                    ChoiceTile(isSelected: choice.engine == item) { model.settings.opponentChoice.engine = item } content: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.title).font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                                // Rechts oben sitzt der Haken.
                                if item == .maia { Text("Empfohlen").font(.subheadline).foregroundStyle(Color.inkMuted).padding(.trailing, 8) }
                            }
                            Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                }
                // Sonst wundert sich, wer noch lernt, über einen zu starken Gegner.
                if isTooStrong {
                    Text("\(choice.engine.title) ist auch auf der leichtesten Stufe stärker, als du gewählt hast. \(OpponentChoice.Engine.maia.title) passt besser.")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("Maia ist eine Entwicklung des CSSLab der Universität Toronto. Stockfish ist eine Entwicklung der Stockfish-Community.")
                    .font(.footnote)
                    .foregroundStyle(Color.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .padding(.top, 4)
        }
    }
}

/// Ein Thema: worum es geht, wozu es gut ist, und das Bedienelement. Ohne Titel trägt ihn das Bedienelement selbst und steht oben.
private struct SetupPanel<Control: View>: View {
    var title: String?
    var text: String?
    @ViewBuilder var control: Control

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    // In normaler Schriftgröße eine Zeile, sonst rutscht auf kleinen iPhones die zweite Engine aus dem Bild. Größere Schrift bricht um.
                    explanation.lineLimit(typeSize > .large ? nil : 1).minimumScaleFactor(0.85)
                }
                control
            } else {
                control
                explanation
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .panel()
    }

    @ViewBuilder private var explanation: some View {
        if let text { Text(text).font(.subheadline).foregroundStyle(Color.inkMuted) }
    }
}
