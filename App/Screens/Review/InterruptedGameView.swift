import PlaySession
import SwiftUI

/// Partiedetails, solange die Partie nicht zu Ende ist: welche das ist, wo sie steht, dann weiterspielen. Ausgewertet wird erst danach.
struct InterruptedGameView: View {
    var record: GameRecord
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.resultTitle).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if let text = record.standText { Text(text).foregroundStyle(Color.inkMuted) }
                    if record.online != nil {
                        Text("Bei Lichess kann sie inzwischen weitergegangen sein.").foregroundStyle(Color.inkMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let game = try? record.game() {
                    BoardView(placement: game.placement, bottom: record.playerSide, lastMove: record.moves.last)
                        .boardFrame()
                        .frame(maxWidth: 440)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Letzte Stellung")
                }
                GameDetails(record: record)
            }
            .padding([.horizontal, .bottom], 16)
            .padding(.top, 4)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            Button("Weiterspielen") { model.resume(record) }
                .buttonStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .bottomBar()
        }
        .screen()
        .navigationTitle("Partiedetails")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareGameButton(record: record) } }
    }
}
