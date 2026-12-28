import ChessDomain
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
                .preferredColorScheme(model.settings.appearance.colorScheme)
                .tint(Color.action)
                .toggleStyle(CompanionToggleStyle())
                .task { await model.load() }
                .onChange(of: model.settings.boardOptions, initial: true) { model.hub.options = model.settings.boardOptions }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        model.gameLibrary.retry()
                        model.lichess.retryUploads()
                    }
                }
        }
    }
}

extension CompanionApp {
    @ViewBuilder private var root: some View {
        #if DEBUG
        if Demo.showsGallery { GalleryView() } else { RootView() }
        #else
        RootView()
        #endif
    }
}

/// Gegen wen man spielt. Jede Art hat ihren eigenen Bildschirm.
enum GameKind: Hashable { case computer, twoPlayer, online }

enum Route: Hashable {
    /// `from`: Startstellung als FEN, `nil` für die Grundstellung. Online gibt es nur die.
    case newGame(GameKind, from: String? = nil)
    case boardPosition
    case game, games, settings, boardSettings, opponentSettings, coachSettings
    case review(UUID), analysis(UUID), guidedReview(UUID)

    /// Übersicht und beide Analysen teilen sich eine Auswertung.
    var reviewedGame: UUID? {
        switch self {
        case .review(let id), .analysis(let id), .guidedReview(let id): id
        case .newGame, .boardPosition, .game, .games, .settings, .boardSettings, .opponentSettings, .coachSettings: nil
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        @Bindable var gameLibrary = model.gameLibrary
        NavigationStack(path: $model.path) {
            HomeView()
                // Hinter der Einführung nur Hintergrund, auch für VoiceOver. Am `NavigationStack` selbst wirkt das nicht.
                .accessibilityHidden(model.isShowingIntro)
                .navigationDestination(for: Route.self) { route in
                    Group {
                        switch route {
                        case .newGame(.computer, let fen): ComputerGameView(settings: model.settings, start: fen.flatMap(ChessGame.init(fen:)))
                        case .newGame(.twoPlayer, let fen): TwoPlayerGameView(start: fen.flatMap(ChessGame.init(fen:)))
                        case .newGame(.online, _): OnlineGameView()
                        case .boardPosition: BoardPositionView()
                        case .game:
                            if let session = model.session { GameView(session: session).id(session.id) }
                        case .games: GamesView()
                        case .settings: SettingsView()
                        case .boardSettings: BoardSettingsView()
                        case .opponentSettings: OpponentSettingsView()
                        case .coachSettings: CoachSettingsView()
                        case .review(let id):
                            if let review = model.review(for: id) { ReviewOverviewView(session: review) }
                        case .analysis(let id):
                            if let review = model.review(for: id) { AnalysisView(session: review) }
                        case .guidedReview(let id):
                            if let review = model.review(for: id) { GuidedReviewView(session: review) }
                        }
                    }
                    .accessibilityHidden(model.isShowingIntro)
                }
        }
        .overlay {
            ZStack {
                if model.isShowingIntro { IntroModal() }
            }
            .animation(.page, value: model.isShowingIntro)
        }
        .boardSearchWindow()
        .onChange(of: model.path) { _, path in
            if !path.contains(where: { $0.reviewedGame != nil }) { model.closeReview() }
        }
        .alert("Partie nicht gespeichert", isPresented: $gameLibrary.isSavingProblemShown) {
            Button("OK") {}
        } message: {
            Text("Vielleicht ist auf dem iPhone kein Platz mehr frei. Die App versucht es später noch einmal.")
        }
        .sheet(item: $model.boardImport) { BoardImportView(run: $0) }
        .sheet(isPresented: $model.isShowingLichessGames) { LichessGamesView() }
    }
}
