import Coach
import PlaySession
import SwiftUI

/// Der Nutzer sucht den besseren Zug selbst (C15). Wie in der Partie bleibt es bei einer Sprechblase, damit das Brett Platz behält.
struct ExerciseSection: View {
    var exercise: Exercise
    /// Siehe `CoachFigure.former`.
    var former: CoachMood
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let instruction {
                Text(instruction)
                    .font(.headline)
                    .foregroundStyle(Color.led)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brettanweisung")
            }
            CoachBubble(mood: isChecking ? .thinking : .concerned, former: former) {
                let texts = texts
                ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                    CoachParagraphs(text).foregroundStyle(index == texts.count - 1 ? Color.ink : Color.inkMuted)
                }
                if isChecking { ThinkingDots() }
            }
            VStack(alignment: .leading, spacing: 8) {
                if isRejected { SuggestedQuestion(text: "Ich versuche es noch einmal", isAsked: false) { exercise.retry() } }
                if exercise.hint == nil {
                    SuggestedQuestion(text: "Gib mir einen Hinweis", isAsked: false) {
                        // Er gehört zur Lage vor dem Zug.
                        exercise.retry()
                        exercise.showHint()
                    }
                }
                SuggestedQuestion(text: "Zeig mir die Lösung", isAsked: false) { exercise.reveal() }
                if offersBoard { SuggestedQuestion(text: "Ich probiere es am Brett", isAsked: false) { exercise.moveToBoard() } }
            }
            // Bis das Urteil da ist, dauert es nur einen Moment. Die Knöpfe bleiben stehen, damit nichts springt.
            .disabled(isChecking)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: texts)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: instruction)
    }

    private var texts: [String] {
        let task = ["Hier gab es etwas Besseres. Zieh es auf dem Brett.", exercise.hint?.text].compactMap { $0 }
        return switch exercise.state {
        case .wrong(_, let message): task + [message.text]
        case .unchecked: task + ["Den Zug kann ich gerade nicht prüfen. Versuch es gleich noch einmal."]
        case .searching, .checking, .solved, .revealed: task
        }
    }

    private var isChecking: Bool { if case .checking = exercise.state { true } else { false } }

    private var isRejected: Bool {
        switch exercise.state {
        case .wrong, .unchecked: true
        case .searching, .checking, .solved, .revealed: false
        }
    }

    private var offersBoard: Bool { model.hub.state.isConnected && !exercise.isOnBoard && exercise.state == .searching }

    private var instruction: String? {
        guard exercise.isOnBoard, case .connected = model.hub.state else { return nil }
        if model.hub.isSettingUp { return BoardGuide.setupText(for: model.hub.status, on: model.hub.livePlacement, game: exercise.position) }
        return BoardGuide.text(for: model.hub.status, game: exercise.position)
    }
}
