import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Spielt die gezeigte Stellung gegen den Computer weiter (P15): „Hätte ich das gewonnen?“
struct ContinueButton: View {
    var session: ReviewSession
    var stand: BoardScene.Stand
    /// In einer Reihe mit anderen Knöpfen. Dort bleibt er stehen, auch wenn es nichts weiterzuspielen gibt.
    var isWide = false
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false

    var body: some View {
        let position = session.position(at: stand.ply, stand.showing), isPossible = stand.ply > 0 && !position.isOver
        let button = Button("Ab hier weiterspielen") { isChoosing = true }
        Group {
            if isWide { button.buttonStyle(.slim).disabled(!isPossible) } else if isPossible { button.buttonStyle(.compact) }
        }
        .sheet(isPresented: $isChoosing) { ContinueGameView(session: session, position: position, settings: model.settings) }
    }
}

private struct ContinueGameView: View {
    let session: ReviewSession
    let position: ChessGame

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: OpponentChoice

    init(session: ReviewSession, position: ChessGame, settings: AppSettings) {
        self.session = session
        self.position = position
        // Vorgewählt ist der Gegner von damals. Sein Maia-Modell kann inzwischen gelöscht sein.
        var choice = session.record.opponent.map { OpponentChoice($0) } ?? settings.opponentChoice
        choice.maiaModel = settings.opponentChoice.maiaModel
        _choice = State(initialValue: choice)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    StrengthPicker(choice: $choice)
                    OptionList { EngineRow(choice: $choice) }
                }
                .padding(16)
            }
            .screen()
            .safeAreaBar(edge: .bottom) {
                MainBar(piece: Piece(session.side, .king), title: "Weiterspielen", subtitle: subtitle, action: play).padding(16)
            }
            .ignoresSafeArea(.keyboard)
            .navigationTitle("Ab hier weiterspielen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }

    private var subtitle: String {
        "Du spielst \(session.side == .white ? "Weiß" : "Schwarz")" + (position.sideToMove == session.side ? " und bist am Zug" : ", dein Gegner ist am Zug")
    }

    private func play() {
        dismiss()
        model.continueGame(from: position, as: session.side, against: choice.config)
    }
}
