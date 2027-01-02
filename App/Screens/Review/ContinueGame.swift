import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Spielt die gezeigte Stellung gegen den Computer weiter (P15): „Hätte ich das gewonnen?“ Fehlt, wo es nichts weiterzuspielen gibt.
struct ContinueButton: View {
    var session: ReviewSession
    var stand: BoardScene.Stand
    @State private var isChoosing = false

    var body: some View {
        Group {
            if session.positionToContinue(from: stand) != nil { Button("Ab hier weiterspielen") { isChoosing = true }.buttonStyle(.compact) }
        }
        .continueSheet(isPresented: $isChoosing, session: session, stand: stand)
    }
}

extension ReviewSession {
    /// `nil` am Anfang, dort begänne nur eine neue Partie, und wo die Stellung schon entschieden ist.
    func positionToContinue(from stand: BoardScene.Stand) -> ChessGame? {
        let position = position(at: stand.ply, stand.showing)
        return stand.ply > 0 && !position.isOver ? position : nil
    }
}

extension View {
    /// Fragt nach dem Gegner und spielt dann ab `stand` weiter.
    func continueSheet(isPresented: Binding<Bool>, session: ReviewSession, stand: BoardScene.Stand) -> some View {
        modifier(ContinueSheet(isPresented: isPresented, session: session, stand: stand))
    }
}

private struct ContinueSheet: ViewModifier {
    @Binding var isPresented: Bool
    var session: ReviewSession
    var stand: BoardScene.Stand
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            ContinueGameView(session: session, position: session.position(at: stand.ply, stand.showing), settings: model.settings)
        }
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
                    OptionList { PlayStyleRow(choice: $choice) }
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
