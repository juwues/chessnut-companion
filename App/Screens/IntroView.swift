import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Die Einführung als großes Fenster mit Rand ringsum, dahinter bleibt die App abgedunkelt zu sehen.
/// Eigene Ebene statt Systemfenster: Ein Sheet sähe aus, als ließe es sich nach unten wegziehen.
struct IntroModal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Passt zu den Knöpfen im Fenster: deren Ecken plus der Abstand zum Rand.
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        Color.black.opacity(0.4).ignoresSafeArea().accessibilityHidden(true).zIndex(0).transition(.opacity)
        IntroView()
            .clipShape(shape)
            .background { shape.fill(Color.ground).shadow(color: .black.opacity(0.4), radius: 28, y: 12) }
            // Im Dunkeln trägt der Schatten nicht, dort hält die Kante das Fenster vom Hintergrund ab.
            .overlay { shape.strokeBorder(.white.opacity(0.22)).allowsHitTesting(false) }
            .frame(maxWidth: 520, maxHeight: 840)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { model.isShowingIntro = false }
            .compositingGroup()
            // Sonst rutscht die Abdunklung beim Ausblenden über das Fenster.
            .zIndex(1)
            // Geht schneller, als es kommt: Sonst stehen beim Ausblenden zwei Texte übereinander.
            .transition(.asymmetric(insertion: appearance, removal: appearance.animation(.easeIn(duration: 0.18))))
    }

    private var appearance: AnyTransition { reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)) }
}

/// Erst was die App kann, dann das Wichtigste zum Einrichten, zuletzt das Brett für alle, die eins haben.
struct IntroView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSearchingBoard) private var isSearching
    @State private var page = IntroPage.board

    /// Platz, den der schwebende Knopf oben rechts samt Abstand braucht.
    static func closeButtonHeight(_ typeSize: DynamicTypeSize) -> CGFloat { typeSize.isAccessibilitySize ? 76 : 56 }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                // Auf jeder Seite gleich hoch, damit das Bild beim Wischen nicht springt.
                let height = proxy.size.height * (typeSize.isAccessibilitySize ? 0.36 : 0.58)
                TabView(selection: $page) {
                    ForEach(IntroPage.allCases, id: \.self) { item in
                        Group {
                            if let feature = item.feature {
                                FeaturePage(feature: feature, pictureHeight: height) { IntroPicture(page: item, isActive: page == item) }
                            } else if item == .setup {
                                SetupPage()
                            } else {
                                ConnectPage(pictureHeight: height)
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
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .sensoryFeedback(.selection, trigger: page)
    }

    private var closeButton: some View {
        Button { model.isShowingIntro = false } label: {
            SwitchingLabel(page.next != nil ? "Intro überspringen" : "Ohne Brett weiter")
        }
            .buttonStyle(.compact)
            // Die Breite springt mit dem Text, sonst stünde er kurz schief im Knopf.
            .animation(nil, value: page)
            // Der Filz hinter den Bildern ist immer dunkel.
            .modifier(OnFelt(isOn: page != .setup))
            // Mit Brett ist nichts mehr zu überspringen, unten steht „Fertig“.
            .opacity(canSkip ? 1 : 0)
            .disabled(!canSkip)
            .accessibilityHidden(!canSkip)
    }

    private var canSkip: Bool { page.next != nil || offersConnection }

    /// Auf der letzten Seite ist das Verbinden die Hauptaktion, bis es geklappt hat.
    private var offersConnection: Bool { page == .connect && !model.hub.state.isConnected }

    private var footer: some View {
        VStack(spacing: 16) {
            PageDots(page: $page)
            Button {
                if let next = page.next { withAnimation(reduceMotion ? nil : .page) { page = next } }
                else if offersConnection { isSearching.wrappedValue = true }
                else { model.isShowingIntro = false }
            } label: {
                SwitchingLabel(page.next != nil ? "Weiter" : offersConnection ? "Brett verbinden" : "Fertig")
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
    case board, opponents, coach, review, together, setup, connect

    var next: IntroPage? { IntroPage(rawValue: rawValue + 1) }

    /// `nil`, wo eingerichtet wird.
    var feature: (title: String, text: String)? {
        switch self {
        case .board: ("Spiel am echten Brett", "Mit einem Chessnut Board oder alternativ in der App.")
        case .opponents: ("Gegner, die zu dir passen", "Vom Anfänger bis zum Großmeister ist alles dabei. Auf Wunsch verhalten sie sich menschlich und machen auch mal Fehler.")
        case .coach: ("Ein Coach, der mitdenkt", "Er meldet sich selbstständig nach schwachen Zügen und erklärt, was besser wäre. Kommst du nicht weiter, gibt er dir einen Tipp.")
        case .review: ("Aus jeder Partie lernen", "Der Coach bespricht die wichtigsten Züge mit dir. Auch Partien, die du ohne App am Brett gespielt hast, kannst du importieren.")
        case .together: ("Zu zweit, mit Schachuhr", "Spielt gemeinsam an einem Brett. Leg dein iPhone quer, und es wird zur großen Schachuhr.")
        case .setup, .connect: nil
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

/// Letzter Schritt, den man auslassen kann: Viele spielen ohne Brett.
private struct ConnectPage: View {
    var pictureHeight: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        let isConnected = model.hub.state.isConnected
        FeaturePage(feature: isConnected ? ("Dein Brett ist verbunden", "Du kannst jetzt darauf spielen.")
            : ("Hast du ein physisches Brett?", "Schalte es ein und leg es neben dein iPhone."), pictureHeight: pictureHeight) {
            IntroPicture(page: .connect, isActive: true)
        }
    }
}

/// Oben das Bild, darunter Titel und kurzer Text.
private struct FeaturePage<Picture: View>: View {
    var feature: (title: String, text: String)
    var pictureHeight: CGFloat
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(spacing: 0) {
            picture.frame(maxWidth: .infinity).frame(height: pictureHeight)
            ScrollView {
                VStack(spacing: 8) {
                    IntroTitle(feature.title)
                    Text(feature.text).foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct IntroTitle: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader) }
}

// MARK: - Einrichten

/// Was die erste Partie besser macht. Nichts davon ist Pflicht.
private struct SetupPage: View {
    private static let levels: [(title: String, piece: PieceKind, elo: Int)] = [
        ("Ich lerne noch", .pawn, 800), ("Ab und zu", .knight, 1200), ("Regelmäßig", .rook, 1600), ("Im Verein", .queen, 2000),
    ]

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nur was diese Seite eingeschaltet hat, schaltet sie auch wieder aus.
    @State private var turnedOnTargets = false

    var body: some View {
        @Bindable var settings = model.settings
        ScrollView {
            // So eng, dass die dritte Fläche auf dem kleinsten iPhone unten noch hervorschaut. Sonst wirkt die Seite zu Ende.
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    IntroTitle("Für dein erstes Spiel")
                    Text("Alles lässt sich später ändern.").foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.center)
                VStack(spacing: 12) {
                    level
                    engine
                    SetupPanel(text: Explanation.liveCoach) {
                        Toggle("Live-Coach", isOn: $settings.liveCoach).font(.headline)
                    }
                    lichess
                }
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
                .frame(height: IntroView.closeButtonHeight(typeSize))
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16).offset(y: 16)
                }
                .allowsHitTesting(false)
        }
    }

    private var level: some View {
        SetupPanel(title: "Wie oft spielst du?", text: "Danach richtet sich dein erster Gegner.") {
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
                Text("Hebst du eine Figur an, leuchten auf dem Brett die Felder, auf die sie ziehen darf.").font(.subheadline)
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
                                if item == .maia { Text("Empfohlen").font(.subheadline).foregroundStyle(Color.inkMuted) }
                            }
                            Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                }
                // Sonst wundert sich, wer noch lernt, über einen zu starken Gegner.
                if let wish = choice.wish, wish < choice.scale.elo.lowerBound {
                    // Ohne `verbatim` bekäme die Elo-Zahl einen Tausenderpunkt.
                    Text(verbatim: "\(choice.engine.title) beginnt bei Elo \(choice.scale.elo.lowerBound). Zum Lernen ist \(OpponentChoice.Engine.maia.title) leichter.")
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
