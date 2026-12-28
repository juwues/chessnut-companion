import Analysis
import ChessDomain
import SwiftUI

/// Erklärt eine Eröffnung: Das Brett spielt ihre Züge einmal vor und bleibt dann stehen, darunter steht, worum es geht.
struct OpeningSheet: View {
    var note: OpeningNote
    /// Wie in der Partie steht deine Farbe unten.
    var bottom: Side

    /// Beim Öffnen nachgespielt, nicht bei jedem Schritt der Vorführung.
    @State private var game: ChessGame?
    @State private var ply = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(note: OpeningNote, bottom: Side) {
        self.note = note
        self.bottom = bottom
        _game = State(initialValue: note.game)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(note.name).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    if let game { board(game) }
                    CoachParagraphs("\(note.idea)\n\n\(note.plan)")
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .screen()
            .navigationTitle("Eröffnung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .task { await play() }
    }

    private func board(_ game: ChessGame) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BoardView(placement: Placement(fen: game.fen(atPly: ply)) ?? .start, bottom: bottom, lastMove: ply > 0 ? game.moves[ply - 1].move : nil)
                .boardFrame()
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Stellung nach den Zügen der Eröffnung, \(bottom.title) unten")
            Text(game.notation).font(.footnote).foregroundStyle(Color.inkMuted)
        }
    }

    private func play() async {
        guard let count = game?.moves.count, ply < count else { return }
        guard !reduceMotion else {
            ply = count
            return
        }
        // Lange Varianten laufen schneller, damit niemand auf das Ende wartet.
        let pause = Duration.milliseconds(min(700, 5600 / count))
        while ply < count {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            ply += 1
        }
    }
}

private extension ChessGame {
    /// „1. e4 e5 2. Sf3“
    var notation: String {
        moves.map { ($0.side == .white ? "\($0.number). " : "") + GermanNotation.display($0.san) }.joined(separator: " ")
    }
}
