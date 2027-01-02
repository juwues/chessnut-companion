import ChessDomain
import PlaySession
import SwiftUI

/// Die Seite einer Partie, solange sie nicht zu Ende ist: welche das ist, wo sie steht, dann weiterspielen. Ausgewertet wird erst danach.
struct InterruptedGameView: View {
    var record: GameRecord
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    GameTitle(record: record, detail: record.standText)
                    if record.online != nil {
                        Text("Bei Lichess kann sie inzwischen weitergegangen sein.").font(.subheadline).foregroundStyle(Color.inkMuted)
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
            .padding(.top, 8)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            // Wie auf der Startseite. Wo die Partie steht, sagt hier schon die Überschrift.
            MainBar(piece: Piece(record.playerSide, .king), title: "Weiterspielen") { model.resume(record) }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .screen()
        .navigationTitle(record.pageTitle(isShort: typeSize.isAccessibilitySize))
        .navigationBarTitleDisplayMode(.inline)
        .gameMenu(for: record)
    }
}
