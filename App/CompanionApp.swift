import PlaySession
import SwiftUI

@main
struct CompanionApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.make()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .environment(\.boardStyle, model.boardStyle)
                .preferredColorScheme(model.settings.appearance.colorScheme)
                .tint(Color.action)
                .toggleStyle(CompanionToggleStyle())
                .task { await model.load() }
                .onChange(of: model.settings.boardOptions, initial: true) { model.hub.options = model.settings.boardOptions }
                .onChange(of: scenePhase) { _, phase in
                    model.isInForeground = phase != .background
                    if phase == .background { model.settings.lastUse = .now }
                    if phase == .active {
                        model.gameLibrary.retry()
                        model.lichess.retryUploads()
                    }
                }
                // Selbst beendet: Das nächste Öffnen ist wieder ein echter Start. Beendet iOS die App, kommt diese Nachricht nicht.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in model.settings.lastUse = nil }
        }
    }
}

extension CompanionApp {
    @ViewBuilder private var root: some View {
        #if DEBUG
        if Demo.showsGallery { GalleryView() } else if let film = Demo.film { ShareGameView(record: film, pgn: nil) } else { RootView() }
        #else
        RootView()
        #endif
    }
}

/// Gegen wen man spielt. Jede Art hat ihren eigenen Bildschirm.
enum GameKind: Hashable { case computer, twoPlayer, twoDevices, online }

enum Route: Hashable {
    case newGame(GameKind)
    /// Davor die Wahl, wo der andere sitzt.
    case playTogether
    case game, games, settings, news, profile, boardSettings, opponentSettings, coachSettings, boardStyle
    /// `closes`: direkt vom Ende der Partie aus geöffnet. Darunter liegt die Startseite, nicht die Partie.
    case review(UUID, closes: Bool = false)
    case analysis(UUID), guidedReview(UUID)

    /// Übersicht und beide Analysen teilen sich eine Auswertung.
    var reviewedGame: UUID? {
        switch self {
        case .review(let id, _), .analysis(let id), .guidedReview(let id): id
        case .newGame, .playTogether, .game, .games, .settings, .news, .profile, .boardSettings, .opponentSettings, .coachSettings, .boardStyle: nil
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isBehindWindow: Bool { model.isShowingIntro || model.explainer != nil || model.packageOccasion != nil }

    private var sight: AppArrival.Sight {
        if !model.path.isEmpty { return .elsewhere }
        if scenePhase == .background { return .background }
        if model.isShowingIntro { return .behindIntro }
        return scenePhase == .active ? .visible : .covered
    }

    var body: some View {
        @Bindable var model = model
        @Bindable var gameLibrary = model.gameLibrary
        NavigationStack(path: $model.path) {
            HomeView()
                // Hinter der Einführung und den Karten nur Hintergrund, auch für VoiceOver. Am `NavigationStack` selbst wirkt das nicht.
                .accessibilityHidden(isBehindWindow)
                .navigationDestination(for: Route.self) { route in
                    Group {
                        switch route {
                        case .newGame(.computer): ComputerGameView(settings: model.settings)
                        case .newGame(.twoPlayer): TwoPlayerGameView()
                        case .newGame(.twoDevices): TwoDevicesGameView()
                        case .newGame(.online): OnlineGameView()
                        case .playTogether: PlayTogetherView()
                        case .game:
                            // Bei einer Revanche bleibt der Bildschirm stehen, nur die Partie darauf ist eine andere.
                            if let session = model.session { GameView(session: session) }
                        case .games: GamesView()
                        case .settings: SettingsView()
                        case .news: NewsView()
                        case .profile: ProfileView()
                        case .boardSettings: BoardSettingsView()
                        case .opponentSettings: OpponentSettingsView()
                        case .coachSettings: CoachSettingsView()
                        case .boardStyle: BoardStyleView()
                        case .review(let id, let closes):
                            // Aus der Partiensammlung gelesen: Wer von hier weiterspielt, findet beim Zurückgehen den neuen Stand.
                            if let record = model.gameLibrary[id], !record.isFinished {
                                InterruptedGameView(record: record)
                            } else if let review = model.review(for: id) {
                                ReviewOverviewView(session: review, closes: closes)
                            }
                        case .analysis(let id):
                            if let review = model.review(for: id) { AnalysisView(session: review) }
                        case .guidedReview(let id):
                            if let review = model.review(for: id) { GuidedReviewView(session: review) }
                        }
                    }
                    .accessibilityHidden(isBehindWindow)
                }
        }
        .overlay { ArrivalVeil() }
        .invitationBanner(isCovered: isBehindWindow)
        .onChange(of: model.awaitedGame, initial: true) { model.lookOut() }
        .pictureWindow(isPresented: $model.isShowingIntro, fillsScreen: true) { IntroView() }
        .pictureWindow(isPresented: Binding { model.explainer != nil } set: { if !$0 { model.explainer = nil } }) {
            if let explainer = model.explainer { ExplainerCard(explainer: explainer) }
        }
        .pictureWindow(isPresented: Binding { model.packageOccasion != nil } set: { if !$0 { model.packageOccasion = nil } }) { ExtraPackageCard(package: model.package) }
        .boardSearchWindow(resumes: true)
        .onChange(of: sight, initial: true) {
            // Wer zuhört statt hinzusehen, wartet nicht.
            if UIAccessibility.isVoiceOverRunning { model.arrival.finish() }
            model.arrival.see(sight, isCalm: reduceMotion)
        }
        .onChange(of: model.path) { _, path in
            model.pathChanged()
            // Von hier fortgesetzt und dann abgebrochen: Die Seite gehörte zu einer Partie, die es nicht mehr gibt.
            if let id = path.last?.reviewedGame, model.gameLibrary[id] == nil { model.path.removeAll { $0.reviewedGame == id } }
        }
        .alert("Partie nicht gespeichert", isPresented: $gameLibrary.isSavingProblemShown) {
            Button("OK") {}
        } message: {
            Text("Vielleicht ist auf deinem Gerät kein Platz mehr frei. Die App versucht es später noch einmal.")
        }
        .sheet(item: $model.pairing, onDismiss: { model.stopPairing() }) { NearbyPairingView(pairing: $0) }
        // Die Kamera-App hat eine Einladung gescannt.
        .onOpenURL {
            model.arrival.finish()
            model.joinNearby($0)
        }
        .sheet(item: $model.boardImport) { BoardImportView(run: $0) }
        .sheet(item: $model.boardCheck) { check in NavigationStack { BoardCheckView(check: check) { model.boardCheck = nil } } }
        .sheet(item: $model.importPlatform) { AccountGamesView(platform: $0) }
    }
}
