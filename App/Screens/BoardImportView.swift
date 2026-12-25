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
                    ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() }.disabled(run.isRunning) }
                }
            }
            .animation(.page, value: run.state)
        }
        // Mitten in der Übertragung bliebe unklar, was schon auf dem iPhone ist.
        .interactiveDismissDisabled(run.isRunning)
    }

    private var isConnected: Bool { model.hub.state.isConnected }
    private var stored: Int { model.hub.storedGames }

    @ViewBuilder private var content: some View {
        switch run.state {
        case .idle where !isConnected:
            VStack(alignment: .leading, spacing: 24) {
                message("Verbinde zuerst dein Brett", "Dann siehst du, ob darauf Partien liegen.")
                BoardStatusRow().padding(16).panel()
                recordingHelp
            }
        case .idle where stored == 0:
            VStack(alignment: .leading, spacing: 24) {
                message("Keine Partie auf dem Brett", "Alles, was du ohne die App spielst und dort speicherst, erscheint hier.")
                recordingHelp
            }
        case .idle:
            VStack(alignment: .leading, spacing: 24) {
                message(storedTitle, storedText)
                if stored > 1 { olderChoice }
            }
        case .running(let game, let total):
            VStack(alignment: .leading, spacing: 16) {
                message(total == 1 ? "Die Partie wird geladen" : "Partie \(game) von \(total) wird geladen", "Lass das Brett so lange eingeschaltet.")
                ProgressView(value: Double(game - 1) + 0.5, total: Double(total)).tint(Color.active).accessibilityLabel("Fortschritt")
            }
        case .done:
            VStack(alignment: .leading, spacing: 16) {
                message(doneTitle, doneText)
                loadedGames
                if run.older > 0 { olderChoice.padding(.top, 8) }
            }
        case .failed(let problem):
            VStack(alignment: .leading, spacing: 16) {
                message("Das hat nicht ganz geklappt", problem.text)
                if !run.games.isEmpty {
                    Text("Schon geladen").font(.headline)
                    loadedGames
                }
            }
        }
    }

    private func message(_ title: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let text { Text(text).foregroundStyle(Color.inkMuted) }
        }
    }

    /// Seit dem letzten Laden ist auf dem Brett nichts dazugekommen.
    private var isKnown: Bool { model.hub.newGames == 0 }

    private var storedTitle: String {
        if isKnown { return "Keine neue Partie auf dem Brett" }
        return stored == 1 ? "Eine Partie auf dem Brett" : "\(stored) Partien auf dem Brett"
    }

    private var storedText: String {
        if stored > 1, includesOlder { return "Sie kommen auf dein iPhone und lassen sich dort auswerten." }
        if isKnown { return "Seit dem letzten Laden ist keine dazugekommen." }
        return "\(stored == 1 ? "Sie" : "Die neueste") kommt auf dein iPhone und lässt sich dort auswerten. Auf dem Brett bleibt sie liegen."
    }

    private var olderChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Ältere Partien laden", isOn: $includesOlder)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
                .panel()
            Text("Dafür werden die jüngeren vom Brett gelöscht, denn es gibt immer nur die neueste her. Gelöscht wird erst, was auf deinem iPhone gespeichert ist.")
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
        case 1: "Eine Partie geladen"
        default: "\(run.games.count) Partien geladen"
        }
    }

    private var doneText: String? {
        let result = switch run.unreadable {
        case 0 where run.games.isEmpty: "Die neueste ist schon auf deinem iPhone."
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
            VStack(spacing: 0) {
                ForEach(run.games) { record in
                    GameLink(record: record, showsChevron: true) { dismiss() }
                    if record.id != run.games.last?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                }
            }
            .panel()
        }
    }

    @ViewBuilder private var action: some View {
        switch run.state {
        case .idle where isConnected && stored > 0: bar(loadTitle) { load() }
        case .idle, .running: EmptyView()
        case .failed: bar("Noch einmal versuchen") { load() }
        case .done where goesOn: bar("Ältere Partien laden") { load() }
        case .done: bar("Fertig") { dismiss() }
        }
    }

    /// Nach der neuesten sind auch die älteren gewünscht.
    private var goesOn: Bool { run.older > 0 && includesOlder }

    private var loadTitle: String {
        if stored > 1 { return includesOlder ? "\(stored) Partien laden" : "Neueste Partie laden" }
        return isKnown ? "Noch einmal laden" : "Partie laden"
    }

    private func load() { model.importGames(includingOlder: includesOlder) }

    private func bar(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bottomBar()
    }
}

private extension BoardImport.Problem {
    var text: String {
        switch self {
        case .board(.notConnected): "Die Verbindung zum Brett ist weg. Was noch nicht geladen ist, liegt weiter auf dem Brett."
        case .board(.busy): "Das Brett ist noch beschäftigt. Versuch es gleich noch einmal."
        case .board(.noAnswer), .board(.incomplete): "Die Partie kam nicht vollständig an. Sie liegt weiter auf dem Brett."
        case .board(.notDeleted): "Das Brett hat die geladene Partie nicht gelöscht. An ältere Partien kommt die App erst danach heran."
        case .saving: "Auf dem iPhone ließ sich nichts speichern. Prüf, ob noch Platz frei ist. Die Partie liegt weiter auf dem Brett."
        }
    }
}

/// Führt zum Laden und erscheint nur, wenn auf dem Brett etwas Neues liegt.
struct StoredGamesButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.hub.newGames
        if count > 0 {
            Button(count == 1 ? "Eine Partie vom Brett laden" : "\(count) Partien vom Brett laden") { model.showImport() }.buttonStyle(.compact)
        }
    }
}
