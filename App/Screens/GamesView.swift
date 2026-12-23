import PlaySession
import SwiftUI

struct GamesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(months, id: \.title) { month in
                Section {
                    ForEach(month.records) { record in
                        NavigationLink(value: Route.review(record.id)) { GameRow(record: record) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                            .listRowBackground(Color.surface)
                            .swipeActions { Button("Löschen", role: .destructive) { model.delete(record.id) } }
                    }
                } header: {
                    Text(month.title).font(.headline).foregroundStyle(Color.ink).textCase(nil)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Partien")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.finishedGames.isEmpty { Text("Noch keine beendete Partie").foregroundStyle(Color.inkMuted) }
        }
    }

    private var months: [(title: String, records: [GameRecord])] {
        var result: [(title: String, records: [GameRecord])] = []
        for record in model.finishedGames.sorted(by: { $0.startedAt > $1.startedAt }) {
            let title = record.startedAt.formatted(.dateTime.month(.wide).year())
            if result.last?.title == title { result[result.count - 1].records.append(record) } else { result.append((title, [record])) }
        }
        return result
    }
}
