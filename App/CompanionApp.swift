import SwiftUI

@main
struct CompanionApp: App {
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
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.syncUploads() }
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

enum Route: Hashable {
    case newGame, game, games, settings
    case review(UUID)
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .newGame: NewGameView(settings: model.settings)
                    case .game:
                        if let session = model.session { GameView(session: session).id(session.id) }
                    case .games: GamesView()
                    case .settings: SettingsView()
                    case .review(let id): ReviewContainer(id: id)
                    }
                }
        }
        .fullScreenCover(isPresented: $model.isShowingIntro) { IntroView() }
    }
}
