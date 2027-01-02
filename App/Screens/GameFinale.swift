import PlaySession
import SwiftUI

/// Was zum Ende der Partie über dem ganzen Bildschirm passiert: Vibration, Konfetti und der Tipp, der es abkürzt. Wann was kommt, steht in `GameEnding`.
struct GameFinale: ViewModifier {
    let session: GameSession

    @State private var isCelebrating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOver: Bool { session.ending == .cheer }

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: isOver) { _, isOver in
                guard isOver, session.phase != .aborted else { return nil }
                return session.isWonHere ? .success : .impact(weight: .medium)
            }
            .overlay { if isCelebrating { Confetti() } }
            .overlay {
                // Wer den Sieg schneller sehen will, tippt irgendwohin. Was darunter gerade entsteht, soll der Tipp nicht treffen.
                if session.isWonHere, !isOver {
                    Color.clear.contentShape(Rectangle()).onTapGesture { session.skipEnding() }.accessibilityHidden(true)
                }
            }
            .task(id: isOver) {
                isCelebrating = isOver && session.isWonHere && !reduceMotion
                try? await Task.sleep(for: .seconds(Confetti.duration))
                if !Task.isCancelled { isCelebrating = false }
            }
    }
}
