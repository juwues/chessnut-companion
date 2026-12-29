import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Erst was die App kann, dann das Wichtigste zum Einrichten. Von dort geht es direkt in die erste Partie. Gezeigt in `pictureWindow`.
struct IntroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = IntroPage.board

    /// Platz, den der schwebende Knopf oben rechts samt Abstand braucht.
    static func closeButtonHeight(_ typeSize: DynamicTypeSize) -> CGFloat { typeSize.isAccessibilitySize ? 76 : 56 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let height = pictureHeight(proxy.size.height)
                TabView(selection: $page) {
                    ForEach(IntroPage.allCases, id: \.self) { item in
                        Group {
                            switch item {
                            case .board, .opponents, .coach, .together:
                                PicturePage(title: item.title, text: item.text, pictureHeight: height) {
                                    IntroPicture(page: item, isActive: page == item, topInset: Self.closeButtonHeight(typeSize))
                                } content: { features(of: item) }
                                    .frame(maxHeight: .infinity, alignment: .top)
                            case .setup: SetupPage()
                            }
                        }
                        .tag(item)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .overlay(alignment: .topTrailing) { closeButton.padding(.horizontal, 16).padding(.top, 8) }
            footer
        }
        .sensoryFeedback(.selection, trigger: page)
        .onChange(of: page) { _, page in if page == .coach { model.settings.knowsJess = true } }
    }

    /// Auf jeder Seite gleich hoch, damit das Bild beim Wischen nicht springt. Erst bekommt der Text, was er braucht, das Bild den Rest.
    private func pictureHeight(_ height: CGFloat) -> CGFloat {
        typeSize.isAccessibilitySize ? height * 0.36 : min(max(height - 352, height * 0.4), height * 0.58)
    }

    @ViewBuilder private func features(of page: IntroPage) -> some View {
        switch page {
        case .board:
            FeatureRow("Gegnerzüge leuchten auf", "Das Brett zeigt dir mit LEDs, welche Figur wohin zieht.") { FieldMark(piece: Piece(.black, .pawn)) }
            FeatureRow("Jederzeit verbinden", "Über die Startseite oder mitten in der laufenden Partie.", symbol: "dot.radiowaves.left.and.right")
            FeatureRow("Ohne App gespielt?", "Importiere die Partien später von deinem Brett.", symbol: "square.and.arrow.down")
        case .opponents:
            FeatureRow("Du wählst die Stärke", "Stell sie mit einem Regler so ein, wie es dir Spaß macht.", symbol: "slider.horizontal.3")
            FeatureRow("Spielen wie Menschen", "Sie machen Fehler, wie sie auch Menschen deiner Stärke passieren.", symbol: "person.fill")
            FeatureRow("Sie wachsen mit dir", "Wird es zu leicht, schlägt dein Coach dir einen stärkeren vor.", symbol: "chart.line.uptrend.xyaxis")
        case .coach:
            FeatureRow("Meldet sich von selbst", "Nach schwachen Zügen erklärt Jess, was besser wäre.", symbol: "exclamationmark.bubble.fill")
            FeatureRow("Bespricht deine Partien", "So lernst du aus den wichtigsten Zügen jeder Partie.", symbol: "magnifyingglass")
            FeatureRow("Erweiterte Intelligenz", "Eine KI erklärt auch Kniffliges, einschaltbar in den Einstellungen.", note: "Optional", symbol: "brain.fill")
        case .together:
            FeatureRow("An einem Tisch", "Am echten Brett oder gemeinsam an einem Bildschirm.", symbol: "person.2.fill")
            FeatureRow("Mit Schachuhr", "Leg dein Gerät während der Partie quer, dann siehst du beide Zeiten.", symbol: "timer")
            FeatureRow("Jeder am eigenen Gerät", "Im selben Raum per QR-Code oder online über Lichess.", symbol: "globe")
        case .setup: EmptyView()
        }
    }

    /// Schließt nur. Auf der letzten Seite gibt es nichts mehr zu überspringen.
    private var closeButton: some View {
        Button { model.isShowingIntro = false } label: {
            SwitchingLabel(page.next != nil ? "Intro überspringen" : "Fertig")
        }
            .buttonStyle(.compact)
            // Die Breite springt mit dem Text, sonst stünde er kurz schief im Knopf.
            .animation(nil, value: page)
            // Der Filz hinter den Bildern ist immer dunkel.
            .modifier(OnFelt(isOn: page != .setup))
    }

    private var footer: some View {
        VStack(spacing: 16) {
            PageDots(page: $page)
            Button {
                if let next = page.next { withAnimation(reduceMotion ? nil : .page) { page = next } } else {
                    model.isShowingIntro = false
                    // Erst ist das Fenster fort, dann kommt die Partie herein. Sonst schiene sie durch seinen Text.
                    Task {
                        try? await Task.sleep(for: .seconds(0.2))
                        model.startUsualGame()
                    }
                }
            } label: {
                SwitchingLabel(page.next != nil ? "Weiter" : "Jetzt spielen")
            }
            .buttonStyle(.primary)
            .frame(maxWidth: 560)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Deckend: Das Fenster schwebt schon selbst, seine Seiten enden über den Knöpfen.
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [.ground.opacity(0), .ground], startPoint: .top, endPoint: .bottom).frame(height: 16)
                Color.ground
            }
            .padding(.top, -16)
            .allowsHitTesting(false)
        }
    }
}

enum IntroPage: Int, CaseIterable {
    case board, opponents, coach, together, setup

    var next: IntroPage? { IntroPage(rawValue: rawValue + 1) }

    var title: String {
        switch self {
        case .board: "Spiel am echten Brett"
        case .opponents: "Gegner, die zu dir passen"
        case .coach: "Jess, dein Smart Coach"
        case .together: "Zu zweit spielen"
        case .setup: "Für dein erstes Spiel"
        }
    }

    var text: String {
        switch self {
        case .board: "Mit einem Chessnut Board oder alternativ in der App."
        case .opponents: "Vom Anfänger bis zum Großmeister ist alles dabei."
        case .coach: "Denkt mit, erklärt in Alltagssprache und gibt dir Tipps."
        case .together: "Spielt am selben Tisch oder fordert euch aus der Ferne heraus."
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

private struct OnFelt: ViewModifier {
    var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View { content.environment(\.colorScheme, isOn ? .dark : scheme) }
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
    private static let levels: [(title: String, piece: PieceKind, elo: Int)] = [
        ("Ich lerne noch", .pawn, 800), ("Ab und zu", .knight, 1200), ("Regelmäßig", .rook, 1600), ("Im Verein", .queen, 2000),
    ]

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nur was diese Seite eingeschaltet hat, schaltet sie auch wieder aus.
    @State private var turnedOnTargets = false

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            // So eng, dass die dritte Fläche auf dem kleinsten iPhone unten noch hervorschaut. Sonst wirkt die Seite zu Ende.
            VStack(spacing: 16) {
                if typeSize.isAccessibilitySize { heading.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4) }
                VStack(spacing: 12) {
                    level
                    SetupPanel(text: Explanation.liveCoach) {
                        Toggle("Live-Coach", isOn: $settings.liveCoach).font(.headline)
                    }
                    engine
                    lichess
                }
                // Kommt oder geht ein Hinweis, rücken die Flächen darunter ruhig nach.
                .animation(reduceMotion ? nil : .page, value: turnedOnTargets)
                .animation(reduceMotion ? nil : .page, value: isTooStrong)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            // So hoch ist der Auslauf der Leiste darüber.
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Color.ground)
        // Hier schwebt der Knopf oben rechts. Deckend wie die Leiste unten, sonst rollen Schalter und Texte unter ihm durch.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.ground
                .frame(height: typeSize.isAccessibilitySize ? IntroView.closeButtonHeight(typeSize) : 72)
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

    private var level: some View {
        SetupPanel(title: "Wie spielst du bisher?", text: "Danach richtet sich dein erster Gegner.") {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                ForEach(Self.levels, id: \.elo) { level in
                    ChoiceTile(isSelected: model.settings.opponentChoice.wish == level.elo) { choose(level.elo) } content: {
                        VStack(spacing: 6) {
                            PieceTile(piece: Piece(.white, level.piece), size: 32)
                            Text(level.title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.top, 4)
            if turnedOnTargets {
                Text("Auf deinem physischen Brett leuchtet, wohin eine Figur ziehen darf.").font(.subheadline)
            }
        }
    }

    /// Wer noch lernt, sieht am Brett auch, wohin eine Figur ziehen darf.
    private func choose(_ elo: Int) {
        let settings = model.settings
        settings.opponentChoice.wish = elo
        let isLearning = elo == Self.levels[0].elo
        if isLearning, !settings.showsLegalTargets {
            turnedOnTargets = true
            settings.showsLegalTargets = true
        } else if !isLearning, turnedOnTargets {
            turnedOnTargets = false
            settings.showsLegalTargets = false
        }
    }

    /// Die Engine kann gar nicht so schwach spielen wie gewünscht.
    private var isTooStrong: Bool {
        let choice = model.settings.opponentChoice
        return choice.wish.map { $0 < choice.scale.elo.lowerBound } ?? false
    }

    private var engine: some View {
        let choice = model.settings.opponentChoice
        return SetupPanel(title: "Wie soll dein Gegner spielen?") {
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
            }
            .padding(.top, 4)
        }
    }

    private var lichess: some View {
        SetupPanel(title: "Lichess", text: model.lichess.problem?.text ?? Explanation.lichess) {
            if let name = model.lichess.name {
                Text("Angemeldet als \(name)").fixedSize(horizontal: false, vertical: true)
            } else {
                Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden") { model.signInToLichess() }
                    .buttonStyle(.compact)
                    .disabled(model.lichess.isSigningIn)
            }
        }
    }

}

/// Ein Thema: worum es geht, wozu es gut ist, und das Bedienelement. Ohne Titel trägt ihn das Bedienelement selbst und steht oben.
private struct SetupPanel<Control: View>: View {
    var title: String?
    var text: String?
    @ViewBuilder var control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    explanation
                }
                control
            } else {
                control
                explanation
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
    }

    @ViewBuilder private var explanation: some View {
        if let text { Text(text).font(.subheadline).foregroundStyle(Color.inkMuted) }
    }
}
