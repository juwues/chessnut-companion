import PlaySession
import SwiftUI

extension View {
    /// „Partie gelöscht“ mit „Rückgängig“ am unteren Rand. Gehört auf jeden Bildschirm, auf dem man nach dem Löschen landet.
    func deletionNotice() -> some View { modifier(DeletionNotice()) }
}

private struct DeletionNotice: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.safeAreaBar(edge: .bottom, spacing: 0) {
            if let game = model.gameLibrary.trashed {
                notice(game).transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func notice(_ game: GameRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Bei sehr großer Schrift steht der Knopf unter dem Text.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    title
                    Spacer(minLength: 0)
                    undo
                }
                VStack(alignment: .leading, spacing: 4) {
                    title
                    undo
                }
            }
            if model.explainsDeletion {
                Text(explanation(game)).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, model.explainsDeletion ? 14 : 8)
        .frame(maxWidth: 560, minHeight: 60, alignment: .leading)
        .glassEffect(.regular.tint(Color.surface.opacity(0.8)), in: .rect(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    private var title: some View { Text("Partie gelöscht").font(.headline) }
    private var undo: some View { Button("Rückgängig") { model.restoreTrashed() }.buttonStyle(.compact) }

    private func explanation(_ game: GameRecord) -> String {
        if let platform = game.webPage?.platform ?? game.online?.platform { return "Sie verschwindet nur aus dieser App. Bei \(platform.title) bleibt sie erhalten." }
        return "Sie ist gleich endgültig weg. Partien, die auch bei Lichess oder Chess.com liegen, bleiben dort erhalten."
    }
}
