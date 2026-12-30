import Coach
import PlaySession
import SwiftUI

/// Der Nutzer sucht den besseren Zug selbst (C15). Der Coach sagt nur kurz, warum der Zug schwach war, damit unter dem Brett auch die Antworten Platz haben.
struct ExerciseSection: View {
    var exercise: Exercise
    var mood: CoachMood
    /// Siehe `CoachFigure.former`.
    var former: CoachMood
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let instruction {
                Text(instruction)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brettanweisung")
                    // Kommt, wenn die Überschrift darüber Platz gemacht hat, und weicht sofort, wenn sie zurückkehrt. Sonst stünden beide kurz übereinander.
                    .transition(.asymmetric(insertion: .rearranged, removal: .identity))
            }
            CoachBubble(mood: mood, former: former) {
                // Übereinander, sonst schöbe der alte Satz den neuen beim Überblenden nach unten.
                ZStack(alignment: .topLeading) { CoachParagraphs(text).id(text).transition(.sentence) }
                    // Beim Prüfen bleibt die Blase gleich hoch, sonst sprängen die Antworten kurz weg und wieder zurück.
                    .opacity(isChecking ? 0 : 1)
                    .overlay(alignment: .topLeading) { if isChecking { TypingIndicator().transition(.identity) } }
            }
            VStack(alignment: .trailing, spacing: 8) {
                // Bei sehr großer Schrift passt nur die erste Antwort über die Leiste, und am Brett ist der Rückweg die wichtigste.
                if exercise.isOnBoard, typeSize.isAccessibilitySize { wayBack }
                SuggestedReplies {
                    if exercise.isRejected {
                        SuggestionPill(text: "Noch ein Versuch") { exercise.retry() }.transition(.sentence)
                    } else if exercise.hint == nil {
                        SuggestionPill(text: "Gib mir einen Tipp") { exercise.showHint() }.transition(.sentence)
                    }
                    SuggestionPill(text: "Zeig die Lösung") { exercise.reveal() }
                }
                // An derselben Stelle geht es wieder zurück, sonst müsste man erst alle Figuren aufstellen.
                if exercise.isOnBoard {
                    if !typeSize.isAccessibilitySize { wayBack }
                } else if offersBoard {
                    SuggestionPill(text: "Ich probiere es am Brett") { exercise.moveToBoard() }.transition(.sentence)
                }
            }
            // Wächst die Blase darüber, rücken alte und neue Knöpfe gemeinsam.
            .geometryGroup()
            // Bis das Urteil da ist, dauert es nur einen Moment. Die Knöpfe bleiben stehen, damit nichts springt.
            .disabled(isChecking)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: text)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .page, value: instruction)
    }

    private var wayBack: some View {
        SuggestionPill(text: "Doch lieber am Bildschirm") { exercise.leaveBoard() }.transition(.sentence)
    }

    private var text: String {
        switch exercise.state {
        case .wrong(_, let message): message.text
        case .unchecked: "Den Zug kann ich gerade nicht prüfen. Versuch es gleich noch einmal."
        case .searching, .checking, .solved, .revealed: exercise.hint?.text ?? [exercise.flaw, "Zieh selbst etwas Besseres."].compactMap(\.self).joined(separator: "\n\n")
        }
    }

    /// Auch noch, wenn er gelöst hat: Bis die Auflösung diese Seite verdeckt, soll der alte Satz nicht wieder aufblitzen.
    private var isChecking: Bool {
        switch exercise.state {
        case .checking, .solved: true
        case .searching, .wrong, .unchecked, .revealed: false
        }
    }

    private var offersBoard: Bool { model.hub.state.isConnected && exercise.state == .searching }

    private var instruction: String? {
        guard exercise.isOnBoard, case .connected = model.hub.state else { return nil }
        if model.hub.isSettingUp { return BoardGuide.setupText(for: model.hub.status, on: model.hub.livePlacement, game: exercise.position) }
        return BoardGuide.text(for: model.hub.status, game: exercise.position)
    }
}
