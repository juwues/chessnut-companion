import ChessComKit
import PlaySession
import SwiftUI

/// Eigene Partien bei Lichess oder Chess.com. Wer eine antippt, holt sie in die App und wertet sie aus.
struct AccountGamesView: View {
    var platform: ChessPlatform

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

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
            .navigationTitle("Partien von \(platform.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .animation(.page, value: games?.games.count)
            .animation(.page, value: isTyping)
        }
        // Auch gleich nach der Anmeldung.
        .task(id: name) { await model.loadAccountGames() }
    }

    private var games: AccountGames? { model.accountGames }
    private var name: String? { model.accountName(platform) }
    private var found: [GameRecord] { games?.games ?? [] }

    @ViewBuilder private var content: some View {
        if name == nil {
            switch platform {
            case .lichess:
                VStack(alignment: .leading, spacing: 16) {
                    picture
                    WindowMessage("Werte deine Lichess-Partien aus", "Melde dich an, dann siehst du hier, was du dort gespielt hast. Du kannst alles mit deinem Coach besprechen, genau wie Partien aus der App.")
                    if let problem = model.lichess.problem { Text(problem.text) }
                }
            case .chessCom:
                VStack(alignment: .leading, spacing: 16) {
                    // Neben der Tastatur ist auf kleinen iPhones nur Platz für Frage und Feld.
                    if !isTyping { picture.transition(.opacity) }
                    WindowMessage("Wie heißt du bei Chess.com?", "Dann siehst du hier deine Partien und kannst sie auswerten. Ein Passwort braucht es nicht, beendete Partien sind dort öffentlich.")
                    nameField
                    if let problem = model.chessCom.problem { Text(problem.text(platform)) }
                }
            }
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
            WindowMessage("Das hat nicht geklappt", problem.text(platform))
        } else if let games, !games.isLoading {
            // Mit Zusatz, falls dort nur Varianten liegen.
            WindowMessage("Keine Partie gefunden", "Unter „\(name ?? "")“ liegt bei \(platform.title) keine beendete Partie im Standardschach.")
        } else {
            ProgressView("Partien werden gesucht").frame(maxWidth: .infinity).padding(.top, 48)
        }
    }

    @ViewBuilder private var picture: some View {
        // Bei sehr großer Schrift zählt der Platz für die Wörter.
        if !typeSize.isAccessibilitySize { CoachedBoardPicture() }
    }

    private var nameField: some View {
        TextField("Name bei Chess.com", text: $typed, prompt: Text("Name bei Chess.com").foregroundStyle(Color.inkMuted))
            .textContentType(.username)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .focused($isTyping)
            .onSubmit { if canConnect { connect() } }
            .disabled(model.chessCom.isChecking)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .outlined()
    }

    @ViewBuilder private var older: some View {
        if let games {
            if let problem = games.problem { Text(problem.text(platform)) }
            if games.isLoading || games.hasOlder {
                Button(games.isLoading ? "Partien werden gesucht" : games.problem == nil ? "Ältere Partien anzeigen" : "Noch einmal versuchen", action: load)
                    .buttonStyle(.secondary)
                    .waiting(games.isLoading)
            }
        }
    }

    @ViewBuilder private var action: some View {
        if name == nil {
            switch platform {
            case .lichess:
                Button(model.lichess.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden") { model.signInToLichess() }
                    .windowAction()
                    .waiting(model.lichess.isSigningIn)
            case .chessCom:
                Button(model.chessCom.isChecking ? "Name wird geprüft" : "Partien suchen", action: connect)
                    .windowAction()
                    .waiting(model.chessCom.isChecking)
                    .disabled(!canConnect)
            }
        } else if found.isEmpty, games?.problem != nil {
            Button("Noch einmal versuchen", action: load).windowAction()
        }
    }

    private var canConnect: Bool { ChessComClient.isName(typed.trimmingCharacters(in: .whitespacesAndNewlines)) }

    private func connect() { Task { await model.chessCom.connect(typed) } }
    private func load() { Task { await model.loadAccountGames() } }
}

private extension AccountGames.Problem {
    func text(_ platform: ChessPlatform) -> String {
        switch self {
        case .offline: "Keine Verbindung zu \(platform.title)."
        case .signedOut: "\(platform.title) hat die Anmeldung beendet. Melde dich neu an."
        case .rateLimited: "\(platform.title) bittet um eine Pause. Versuch es in einer Minute noch einmal."
        case .failed: "\(platform.title) hat nicht wie erwartet geantwortet."
        case .unknownName: "Unter diesem Namen gibt es bei \(platform.title) kein Konto. Stimmt die Schreibweise?"
        }
    }
}
