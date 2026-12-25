import ChessDomain
import PlaySession
import SwiftUI

/// Zu zweit muss jemand los, der Computer spielt für ihn weiter.
struct HandoverView: View {
    let session: GameSession

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OpponentDraft
    @State private var side: Side

    init(session: GameSession, settings: AppSettings) {
        self.session = session
        _draft = State(initialValue: OpponentDraft(settings.opponent))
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
                                SideTile(sides: [item], title: session.name(of: item), isSelected: side == item) { side = item }
                            }
                        }
                    }
                    OpponentPicker(draft: $draft)
                    OpponentDetails(draft: $draft)
                }
                .padding(16)
            }
            .screen()
            .safeAreaBar(edge: .bottom) {
                OpponentStartBar(draft: draft, title: "Computer übernimmt", subtitle: "Die Partie geht genau hier weiter", action: handOver).padding(16)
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
        model.settings.opponent = draft.config
        session.letComputerTakeOver(side, as: draft.config)
        dismiss()
    }
}
