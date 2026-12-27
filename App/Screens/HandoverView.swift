import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Zu zweit muss jemand los, der Computer spielt für ihn weiter.
struct HandoverView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: OpponentChoice
    @State private var side: Side

    init(session: GameSession, settings: AppSettings) {
        self.session = session
        _choice = State(initialValue: settings.opponentChoice)
        _side = State(initialValue: session.playerSide.opposite)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Für wen?").font(.headline)
                        HStack(spacing: 8) {
                            ForEach(Side.allCases, id: \.self) { item in
                                SideTile(side: item, title: session.name(of: item), isSelected: side == item) { side = item }
                            }
                        }
                    }
                    StrengthPicker(choice: $choice)
                    OptionList { EngineRow(choice: $choice) }
                }
                .padding(16)
            }
            .screen()
            .safeAreaBar(edge: .bottom) {
                MainBar(piece: Piece(.black, .knight), title: "Computer übernimmt", subtitle: "Ab dieser Stellung", action: handOver).padding(16)
            }
            .ignoresSafeArea(.keyboard)
            .navigationTitle("Computer spielt weiter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        // Während das Fenster offen ist, kann am Brett die Partie enden.
        .onChange(of: session.canHandOver) { _, isPossible in if !isPossible { dismiss() } }
    }

    private func handOver() {
        model.settings.opponentChoice.wish = choice.wish
        session.letComputerTakeOver(side, as: choice.config)
        dismiss()
    }
}
