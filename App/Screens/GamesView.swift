import ChessDomain
import PlaySession
import SwiftUI

struct GamesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.games.isEmpty, unreadable == nil { empty } else { list }
        }
        .deletionNotice()
        .screen()
        .navigationTitle("Partien")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { ImportSources() } label: {
                    // Das Symbol allein sagt nicht, was hier in die App kommt. Aus einem `Label` zeigt die Kopfleiste nur das Symbol, egal mit welchem Stil.
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                        Text("Importieren")
                    }
                }
                .tint(Color.ink)
            }
        }
    }

    private var empty: some View {
        EmptyNotice("Spiel eine Partie, danach sehen wir sie uns gemeinsam an.") {
            MainBar(piece: Piece(.white, .knight), title: "Neue Partie", subtitle: "Computer-Gegner") { model.path.append(.newGame(.computer)) }
            Menu("Partien importieren") { ImportSources() }.menuStyle(.button).buttonStyle(.quiet)
        }
    }

    private var list: some View {
        List {
            if let unreadable {
                Text(unreadable)
                    .foregroundStyle(Color.inkMuted)
                    .listRowBackground(Color.surface)
            }
            if model.hub.newGames > 0 {
                Section {
                    StoredGamesRow()
                        // Bündig mit den Partien darunter.
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.surface)
                }
            }
            ForEach(months, id: \.title) { month in
                Section {
                    ForEach(month.records) { record in
                        GameLink(record: record)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.surface)
                            .swipeActions {
                                // Ohne eigene Farbe nähme der Knopf das Grün der App an.
                                Button("Löschen", systemImage: "trash", role: .destructive) { model.trash(record.id) }.tint(.red)
                            }
                    }
                } header: {
                    Text(month.title).font(.headline).foregroundStyle(Color.ink).textCase(nil)
                }
            }
        }
        .scrollContentBackground(.hidden)
        // Die Zeile vom Brett hat keine Überschrift, die sie von der Kopfleiste trennt.
        .contentMargins(.top, model.hub.newGames > 0 ? 8 : 0, for: .scrollContent)
        .animation(.page, value: model.hub.newGames > 0)
    }

    private var unreadable: String? {
        switch model.gameLibrary.unreadable {
        case 0: nil
        case 1: "Eine gespeicherte Partie lässt sich nicht öffnen. Ihre Datei bleibt auf deinem Gerät."
        case let count: "\(count) gespeicherte Partien lassen sich nicht öffnen. Ihre Dateien bleiben auf deinem Gerät."
        }
    }

    private var months: [(title: String, records: [GameRecord])] {
        var result: [(title: String, records: [GameRecord])] = []
        for record in model.games {
            let title = record.lastPlayedAt.formatted(.dateTime.month(.wide).year())
            if result.last?.title == title { result[result.count - 1].records.append(record) } else { result.append((title, [record])) }
        }
        return result
    }
}

/// Woher Partien in die App kommen können, als Einträge eines Menüs.
struct ImportSources: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            Button("Vom Bluetooth-Schachbrett", image: .physicalBoard) { model.showImport() }
            ForEach(ChessPlatform.allCases) { platform in
                Button("Von \(platform.title)", image: platform.icon) { model.showGames(from: platform) }
            }
        }
        // Grau wie in den Einstellungen. Im Grün der App sähe der Bauer aus wie ein verfälschtes Logo von Chess.com.
        .tint(Color.inkMuted)
    }
}

/// Gefundene oder importierte Partien in einem Fenster. Antippen schließt es und öffnet die Auswertung.
struct LoadedGames: View {
    var games: [GameRecord]
    var onOpen: (GameRecord) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(games) { record in
                GameLink(record: record, showsMark: false) { onOpen(record) }
                if record.id != games.last?.id { GameDivider(showsMark: false) }
            }
        }
        .panel()
    }
}

/// Zeile einer Partie. Sie öffnet immer deren Seite, auch bei einer unterbrochenen.
struct GameLink: View {
    var record: GameRecord
    var showsMark = true
    /// Läuft vor dem Seitenwechsel, etwa um ein Fenster zu schließen.
    var onOpen: () -> Void = {}

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            onOpen()
            model.path.append(.review(record.id))
        } label: {
            HStack(spacing: 0) {
                GameRow(record: record, showsMark: showsMark)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.inkMuted)
                    // Die Zeile bringt rechts schon ihren Rand mit. Der Pfeil gehört näher an den Text als an die Kante.
                    .padding(.leading, -8)
                    .padding(.trailing, 16)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Partiedetails öffnen")
    }
}
