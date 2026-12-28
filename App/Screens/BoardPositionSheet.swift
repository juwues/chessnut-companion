import ChessDomain
import PlaySession
import SwiftUI

/// Fragt beim Start einer Partie nach, wenn auf dem Brett schon eine andere Stellung steht (P16). Die Partie beginnt erst mit der Antwort.
struct BoardPositionSheet: View {
    /// Deine Farbe gegen den Computer. Zu zweit `nil`.
    var ownSide: Binding<Side>?
    /// Zu zweit können die Seiten Namen haben.
    var name: (Side) -> String = { $0.title }
    /// Ohne Partie geht es mit der Grundstellung los.
    var begin: (ChessGame?) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var side = Side.white
    @State private var isAnswered = false

    var body: some View {
        let placement = model.hub.state.isConnected ? model.hub.livePlacement : nil
        let start = placement?.start(sideToMove: side)
        let game = start.flatMap { try? $0.get().game }
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let placement, let start {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Auf deinem physischen Brett steht nicht die Grundstellung.")
                                .foregroundStyle(Color.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                            if !typeSize.isAccessibilitySize { board(placement) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        question(start)
                        if let ownSide {
                            OptionList { ChoiceRow(title: "Deine Farbe", options: Side.allCases, selection: ownSide) { $0.title } }
                        }
                        // Bei sehr großer Schrift stünde die Frage sonst unsichtbar unter dem Rand.
                        if typeSize.isAccessibilitySize { board(placement) }
                    } else {
                        WindowMessage("Dein physisches Brett ist nicht verbunden", "Sobald es wieder da ist, siehst du hier deine Figuren.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .screen()
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 8) {
                    MainBar(piece: Piece(ownSide?.wrappedValue ?? game?.sideToMove ?? .white, .knight), title: "Ab hier starten", subtitle: hint(game)) { answer(game) }
                        .disabled(game == nil)
                    Button("Mit Grundstellung starten") { answer(nil) }.buttonStyle(.secondary)
                }
                .padding(16)
                .bottomBar()
            }
            .navigationTitle("Aufstellung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                if placement != nil {
                    // Ohne Grundstellung ist nur geschätzt, wie herum das Brett steht.
                    ToolbarItem(placement: .primaryAction) { Button("Bild drehen", systemImage: "arrow.up.arrow.down") { model.hub.turn() }.labelStyle(.iconOnly) }
                }
            }
        }
        // Wer die Figuren inzwischen aufgebaut hat, hat die Frage damit beantwortet.
        .onChange(of: placement) { _, new in if new == .start { answer(nil) } }
    }

    private func board(_ placement: Placement) -> some View {
        BoardView(placement: placement)
            .boardFrame()
            .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.55, 360) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Stellung auf deinem physischen Brett")
            .frame(maxWidth: .infinity)
    }

    private func answer(_ game: ChessGame?) {
        // Während das Fenster zugeht, meldet das Brett weiter Änderungen.
        guard !isAnswered else { return }
        isAnswered = true
        dismiss()
        begin(game)
    }

    private func hint(_ game: ChessGame?) -> String {
        guard let game else { return "Erst muss die Stellung passen" }
        guard let ownSide else { return "\(name(game.sideToMove)) beginnt" }
        return ownSide.wrappedValue == game.sideToMove ? "Du beginnst mit \(game.sideToMove.title)" : "Dein Gegner beginnt"
    }

    @ViewBuilder private func question(_ start: Result<BoardStart, PlacementProblem>) -> some View {
        switch start {
        case .success(let start):
            NewGameQuestion(text: "Wer ist am Zug?") {
                if let reason = start.reason {
                    Text(reason).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
                } else {
                    SegmentedChoice(options: Side.allCases, selection: $side) { $0.title }
                }
            }
        case .failure(let problem):
            VStack(alignment: .leading, spacing: 8) {
                Text(problem.title).font(.title2.weight(.semibold)).foregroundStyle(Color.led)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("stellungsproblem")
                Text(problem.remedy).foregroundStyle(Color.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Partie, die auf dem Brett beginnen kann.
private struct BoardStart {
    let game: ChessGame
    /// Warum nur eine Seite am Zug sein kann. `nil`, wenn der Nutzer die Wahl hat.
    let reason: String?
}

private extension Placement {
    /// `side` gilt, wenn die Stellung es zulässt.
    func start(sideToMove side: Side) -> Result<BoardStart, PlacementProblem> {
        Result { () throws(PlacementProblem) in try startableGames() }.flatMap { games in
            guard let game = games.first(where: { $0.sideToMove == side }) ?? games.first else { return .failure(.bothInCheck) }
            guard games.count == 1 else { return .success(BoardStart(game: game, reason: nil)) }
            let name = game.sideToMove.title
            return .success(BoardStart(game: game, reason: game.checkedKing == nil ? "\(name), die andere Seite hätte keinen Zug." : "\(name) steht im Schach und ist deshalb am Zug."))
        }
    }
}
