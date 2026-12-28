import PlaySession
import SwiftUI

/// Eigene Partien bei Lichess. Wer eine antippt, holt sie in die App und wertet sie aus.
struct LichessGamesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .screen()
            .safeAreaBar(edge: .bottom, spacing: 0) { action }
            .navigationTitle("Partien von Lichess")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
            .animation(.page, value: games?.games.count)
        }
        // Auch gleich nach der Anmeldung.
        .task(id: name) { await model.loadLichessGames() }
    }

    private var games: LichessGames? { model.lichessGames }
    private var name: String? { model.lichess.name }
    private var found: [GameRecord] { games?.games ?? [] }

    @ViewBuilder private var content: some View {
        if name == nil {
            WindowMessage("Werte deine Lichess-Partien aus", "Melde dich an, dann siehst du hier, was du dort gespielt hast. Coach-Besprechungen sind genauso möglich wie bei Partien in der App.")
            if let problem = model.lichess.problem { Text(problem.text).padding(.top, 16) }
        } else if !found.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                WindowMessage("Welche Partie möchtest du auswerten?")
                LoadedGames(games: found) { record in
                    games?.keep(record)
                    dismiss()
                }
                older
            }
        } else if let problem = games?.problem {
            WindowMessage("Das hat nicht geklappt", problem.text)
        } else if let games, !games.isLoading {
            // Mit Zusatz, falls dort nur Varianten liegen.
            WindowMessage("Keine Partie gefunden", "Unter „\(name ?? "")“ liegt bei Lichess keine beendete Partie im Standardschach.")
        } else {
            ProgressView("Partien werden gesucht").frame(maxWidth: .infinity).padding(.top, 48)
        }
    }

    @ViewBuilder private var older: some View {
        if let games {
            if let problem = games.problem { Text(problem.text) }
            if games.isLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 56).accessibilityLabel("Partien werden gesucht")
            } else if games.hasOlder {
                Button(games.problem == nil ? "Ältere Partien anzeigen" : "Noch einmal versuchen", action: load).buttonStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var action: some View {
        if name == nil {
            Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden") { model.signInToLichess() }
                .windowAction()
                .disabled(model.lichess.isSigningIn)
        } else if found.isEmpty, games?.problem != nil {
            Button("Noch einmal versuchen", action: load).windowAction()
        }
    }

    private func load() { Task { await model.loadLichessGames() } }
}

private extension LichessGames.Problem {
    var text: String {
        switch self {
        case .offline: "Keine Verbindung zu Lichess."
        case .signedOut: "Lichess hat die Anmeldung beendet. Melde dich neu an."
        case .rateLimited: "Lichess bittet um eine Pause. Versuch es in einer Minute noch einmal."
        case .failed: "Lichess hat nicht wie erwartet geantwortet."
        }
    }
}
