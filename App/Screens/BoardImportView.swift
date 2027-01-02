import BoardLink
import PlaySession
import SwiftUI

/// Holt Partien, die ohne App gespielt wurden, vom Brett auf das iPhone.
struct BoardImportView: View {
    let run: BoardImport

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Löscht auf dem Brett und wird deshalb nicht gemerkt.
    @State private var includesOlder = false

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
            .navigationTitle("Partien vom Brett")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if run.state != .done || goesOn {
                    ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() }.disabled(run.isRunning) }
                }
            }
            .animation(.page, value: run.state)
        }
        // Mitten in der Übertragung bliebe unklar, was schon auf dem iPhone ist.
        .interactiveDismissDisabled(run.isRunning)
        .boardSearchWindow()
    }

    private var isConnected: Bool { model.hub.state.isConnected }
    private var stored: Int { model.hub.storedGames }

    @ViewBuilder private var content: some View {
        switch run.state {
        case .idle where !isConnected:
            VStack(alignment: .leading, spacing: 24) {
                WindowMessage("Verbinde zuerst dein Bluetooth-Schachbrett", "Dann siehst du, ob darauf Partien liegen.")
                BoardStatusRow().padding(16).panel()
                recordingHelp
            }
        case .idle where model.hub.model?.recordsGames == false:
            WindowMessage("Von diesem Brett geht das noch nicht", "Wie \(model.hub.boardName ?? "es") Partien aufzeichnet, ist nicht bekannt. Was du mit der App spielst, findest du unter „Partien“.")
        case .idle where stored == 0:
            VStack(alignment: .leading, spacing: 24) {
                WindowMessage("Keine Partie auf dem Brett", "Alles, was du ohne die App spielst und dort speicherst, erscheint hier.")
                recordingHelp
            }
        case .idle:
            VStack(alignment: .leading, spacing: 24) {
                WindowMessage(storedTitle, storedText)
                if stored > 1 { olderChoice }
            }
        case .running(let game, let total):
            VStack(alignment: .leading, spacing: 16) {
                WindowMessage(total == 1 ? "Die Partie wird importiert" : "Partie \(game) von \(total) wird importiert", "Lass das Brett so lange eingeschaltet.")
                ProgressView(value: Double(game - 1) + 0.5, total: Double(total)).tint(Color.active).accessibilityLabel("Fortschritt")
            }
        case .done:
            VStack(alignment: .leading, spacing: 16) {
                WindowMessage(doneTitle, doneText)
                loadedGames
                if run.older > 0 { olderChoice.padding(.top, 8) }
            }
        case .failed(let problem):
            VStack(alignment: .leading, spacing: 16) {
                WindowMessage("Das hat nicht ganz geklappt", problem.text)
                if !run.games.isEmpty {
                    Text("Schon importiert").font(.headline)
                    loadedGames
                }
            }
        }
    }

    /// Seit dem letzten Import ist auf dem Brett nichts dazugekommen.
    private var isKnown: Bool { model.hub.newGames == 0 }

    private var storedTitle: String {
        if isKnown { return "Keine neue Partie auf dem Brett" }
        return stored == 1 ? "Eine Partie auf dem Brett" : "\(stored) Partien auf dem Brett"
    }

    private var storedText: String {
        if stored > 1, includesOlder { return "Sie kommen auf dein Gerät und lassen sich dort auswerten." }
        if isKnown { return "Seit dem letzten Import ist keine dazugekommen." }
        return "\(stored == 1 ? "Sie" : "Die neueste") kommt auf dein Gerät und lässt sich dort auswerten. Auf dem Brett bleibt sie liegen."
    }

    private var olderChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Ältere Partien importieren", isOn: $includesOlder)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
                .panel()
            Text("Dafür werden die jüngeren vom Brett gelöscht, denn es gibt immer nur die neueste her. Gelöscht wird erst, was auf deinem Gerät gespeichert ist.")
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
        }
    }

    private var recordingHelp: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("So zeichnet das Brett auf").font(.headline)
            Text("Stell die Figuren auf und drück am Brett die Taste für eine neue Partie. Halte sie am Ende drei Sekunden lang gedrückt, dann ist die Partie gespeichert.")
                .foregroundStyle(Color.inkMuted)
        }
    }

    private var doneTitle: String {
        switch run.games.count {
        case 0: "Keine neue Partie"
        case 1: "Eine Partie importiert"
        default: "\(run.games.count) Partien importiert"
        }
    }

    private var doneText: String? {
        let result = switch run.unreadable {
        case 0 where run.games.isEmpty: "Die neueste ist schon auf deinem Gerät."
        case 0: run.games.count == 1 ? "Tipp sie an, um sie auszuwerten." : "Tipp eine an, um sie auszuwerten."
        case 1: "In einer Aufzeichnung war keine Partie zu erkennen."
        default: "In \(run.unreadable) Aufzeichnungen war keine Partie zu erkennen."
        }
        return switch run.older {
        case 0: result
        case 1: "\(result) Auf dem Brett liegt noch eine ältere."
        default: "\(result) Auf dem Brett liegen noch \(run.older) ältere."
        }
    }

    @ViewBuilder private var loadedGames: some View {
        if !run.games.isEmpty {
            LoadedGames(games: run.games) { _ in dismiss() }
        }
    }

    @ViewBuilder private var action: some View {
        switch run.state {
        case .idle where isConnected && stored > 0: bar(loadTitle) { load() }
        case .idle, .running: EmptyView()
        case .failed: bar("Noch einmal versuchen") { load() }
        case .done where goesOn: bar("Ältere Partien importieren") { load() }
        case .done: bar("Fertig") { dismiss() }
        }
    }

    /// Nach der neuesten sind auch die älteren gewünscht.
    private var goesOn: Bool { run.older > 0 && includesOlder }

    private var loadTitle: String {
        if stored > 1 { return includesOlder ? "\(stored) Partien importieren" : "Neueste Partie importieren" }
        return isKnown ? "Noch einmal importieren" : "Partie importieren"
    }

    private func load() { model.importGames(includingOlder: includesOlder) }

    private func bar(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).windowAction()
    }
}

private extension BoardImport.Problem {
    var text: String {
        switch self {
        case .board(.notConnected): "Die Verbindung zum Brett ist weg. Was noch nicht importiert ist, liegt weiter auf dem Brett."
        case .board(.busy): "Das Brett ist noch beschäftigt. Versuch es gleich noch einmal."
        case .board(.noAnswer), .board(.incomplete): "Die Partie kam nicht vollständig an. Sie liegt weiter auf dem Brett."
        case .board(.notDeleted): "Das Brett hat die importierte Partie nicht gelöscht. An ältere Partien kommt die App erst danach heran."
        case .saving: "Auf deinem Gerät ließ sich nichts speichern. Prüf, ob noch Platz frei ist. Die Partie liegt weiter auf dem Brett."
        }
    }
}

/// Führt zum Import und erscheint nur, wenn auf dem Brett etwas Neues liegt.
struct StoredGamesButton: View {
    /// Kurz, wo daneben schon steht, worum es geht.
    var title: String?

    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.hub.newGames
        if count > 0 {
            let full = count == 1 ? "Eine Partie vom Brett importieren" : "\(count) Partien vom Brett importieren"
            Button(title ?? full) { model.showImport() }.accessibilityLabel(full)
        }
    }
}

/// Dasselbe als Zeile über der Partienliste.
struct StoredGamesRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.hub.newGames
        SettingsEntry(title: count == 1 ? "Eine neue Partie auf dem Brett" : "\(count) neue Partien auf dem Brett", icon: Image(.physicalBoard)) {
            StoredGamesButton(title: "Importieren")
        }
    }
}
