import ChessDomain
import PlaySession
import SwiftUI

/// Neue Partie mit den Figuren, die schon auf dem Brett stehen (P16). Gespielt wird danach wie sonst, gegen den Computer oder zu zweit.
struct BoardPositionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var side = Side.white

    var body: some View {
        let placement = model.hub.state.isConnected ? model.hub.livePlacement : nil
        let start = placement?.start(sideToMove: side)
        NewGameScreen(title: "Vom physischen Brett") {
            if let placement, let start {
                VStack(spacing: 8) {
                    BoardView(placement: placement)
                        .boardFrame()
                        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.75, 440) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Stellung auf deinem physischen Brett")
                    // Ohne Grundstellung ist nur geschätzt, wie herum das Brett steht.
                    Button("Bild drehen") { model.hub.turn() }.buttonStyle(.compact)
                }
                .frame(maxWidth: .infinity)
                question(start)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    WindowMessage("Verbinde zuerst dein physisches Brett", "Die Partie beginnt mit den Figuren, die darauf stehen.")
                    BoardStatusRow()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } bar: {
            let fen = start.flatMap { try? $0.get().game.startFEN }
            VStack(spacing: 8) {
                MainBar(piece: Piece(.white, .knight), title: "Gegen Computer", subtitle: fen == nil ? "Erst muss die Stellung passen" : "Mit dieser Stellung",
                        symbol: "chevron.right") { open(.computer, fen) }
                Button("Zu zweit") { open(.twoPlayer, fen) }.buttonStyle(.secondary)
            }
            .disabled(fen == nil)
        }
    }

    private func open(_ kind: GameKind, _ fen: String?) {
        if let fen { model.path.append(.newGame(kind, from: fen)) }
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

/// Führt zur Stellung auf dem Brett, wenn dort etwas Eigenes steht.
struct BoardPositionButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if isOffered { Button("Ab dieser Stellung spielen") { model.path.append(.boardPosition) }.buttonStyle(.compact) }
    }

    /// Nicht für die Grundstellung und nicht für die letzte Partie: Die geht mit „Weiterspielen“ oder in der Auswertung weiter.
    private var isOffered: Bool {
        guard model.hub.state.isConnected, let placement = model.hub.livePlacement, placement != .start,
              placement != (try? model.games.first?.game())?.placement else { return false }
        return switch placement.start(sideToMove: .white) {
        // Mitten im Aufbauen oder nach dem Matt gibt es nichts zu beginnen.
        case .failure(.missingKing), .failure(.extraKing), .failure(.over): false
        // Was hier noch nicht stimmt, erklärt der Bildschirm.
        case .success, .failure: true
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
