import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach führt durch die Highlights der Partie: ein Gedanke je Zug, ohne Zugtabelle.
///
/// Anfang, Züge und Ende sind dieselbe Karte. Beim ersten Zug gleitet sie nach unten und gibt das Brett frei.
struct GuidedReviewView: View {
    @Bindable var session: ReviewSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Der Nutzer hat nach dem besseren Zug gefragt. Frage und Antwort bleiben stehen, auch wenn das Brett zurückwechselt.
    @State private var hasAskedForBetter = false
    @State private var showsBetter = false
    @State private var isAsking = false
    /// Eingefroren beim Betreten eines Zugs, damit Claudes Fassung nicht beim Lesen den Text austauscht.
    @State private var moment: CoachMoment?
    /// Was gerade zu sehen ist. Folgt dem Rundgang mit einer Bewegung.
    @State private var stop = ReviewTour.Stop.start
    @State private var isGoingBack = false
    /// Der letzte Wechsel begann am Anfang oder Ende, wo kein Brett zu sehen ist.
    @State private var comesFromEdge = true
    /// Lage von Frage und Antwort auf der Karte.
    @State private var answerFrame: CGRect?
    @Namespace private var coachStage

    var body: some View {
        BoardDrawer(showsBoard: showsBoard, focus: session.focus(on: moment, showsBetter: showsBetter), bottom: session.record.playerSide,
                    page: AnyHashable(stop), answer: answerFrame) {
            ReviewBoard(session: session, moment: moment, showsBetter: showsBetter)
        } content: {
            // Übereinander statt untereinander, sonst schöbe der alte Text den neuen beim Wechsel nach unten.
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 16) {
                    switch stop {
                    case .start: opening
                    case .end: closing
                    case .move: step
                    }
                }
                .id(stop)
                .transition(turn)
            }
            .overlay(alignment: .topLeading) { if !reduceMotion { TravellingCoach(stage: coachStage, mood: mood) } }
        }
        // Bei reduzierter Bewegung blendet die Karte über, statt zu gleiten.
        .id(reduceMotion && showsBoard)
        .transition(.opacity)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !isAsking { TourControls(session: session, finishTitle: "Fertig") { dismiss() } }
        }
        .screen()
        .navigationTitle("Mit dem Coach")
        .navigationSubtitle(session.tour.highlightProgress ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Hier geht es immer nur um erwähnenswerte Züge, gute wie schlechte. Alle zeigt die vollständige Analyse.
            session.tour.highlightsOnly = true
            session.requestReport()
        }
        .onDisappear { session.tour.restart() }
        .onChange(of: session.tour.stop, initial: true) { old, new in
            isGoingBack = order(new) < order(old)
            comesFromEdge = old == .start || old == .end
            withAnimation(.smooth(duration: reduceMotion ? 0.2 : 0.5)) {
                stop = new
                showsBetter = false
                hasAskedForBetter = false
                answerFrame = nil
                moment = session.shownMoment
            }
        }
    }

    private var showsBoard: Bool { if case .move = stop { true } else { false } }

    /// Der Text zum nächsten Zug kommt von rechts, zurück geht es von links.
    /// Bewegt sich die ganze Karte, wartet er, bis die Figur an ihrem Platz ist.
    private var turn: AnyTransition {
        if reduceMotion { return .opacity }
        let removal = AnyTransition.opacity.animation(.easeOut(duration: 0.15))
        guard showsBoard, !comesFromEdge else {
            return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.2)), removal: removal)
        }
        return .asymmetric(insertion: .opacity.combined(with: .offset(x: isGoingBack ? -32 : 32)), removal: removal)
    }

    private var mood: CoachMood {
        switch stop {
        case .start: session.reportState == .loading ? .thinking : .calm
        case .move: session.shownHighlight?.kind.mood ?? .calm
        case .end: .pleased
        }
    }

    /// Platz für die wandernde Figur, oder die Figur selbst, wenn sie nicht wandern soll.
    private var figureStage: Namespace.ID? { reduceMotion ? nil : coachStage }

    private func order(_ stop: ReviewTour.Stop) -> Int {
        switch stop {
        case .start: -1
        case .move(let index): index
        case .end: .max
        }
    }

    // MARK: - Anfang und Ende

    @ViewBuilder private var opening: some View {
        CoachBubble(style: .large, mood: mood, title: "Gehen wir deine Partie durch") {
            // Das kurze Fazit stand schon in der Übersicht, hier kommt nur Claudes ausführlicheres dazu.
            if let summary = session.claudeReport?.summary, summary != session.verdict?.text {
                CoachParagraphs(summary).transition(.opacity)
            }
            Text(outlook).fixedSize(horizontal: false, vertical: true)
        }
        .environment(\.coachStage, figureStage)
        .animation(.easeInOut(duration: 0.3), value: session.claudeReport)
        switch session.reportState {
        case .loading:
            Label { Text("Die Erklärungen werden noch ausführlicher. Du kannst schon loslegen.") } icon: { ProgressView().controlSize(.small) }
                .font(.subheadline)
                .foregroundStyle(Color.inkMuted)
        case .failed(let error):
            HStack {
                Text("\(error.text) So lange gibt es die kurzen Erklärungen.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Noch einmal") { session.requestReport() }.buttonStyle(.compact)
            }
        case .idle, .done: EmptyView()
        }
    }

    private var outlook: String {
        let kinds = session.highlights.map(\.kind)
        guard !kinds.isEmpty else {
            return "Mir ist kein Zug aufgefallen, über den wir sprechen müssten. In der vollständigen Analyse kannst du dir jeden Zug ansehen."
        }
        let groups: [(count: Int, one: String, many: String)] = [
            (kinds.count { $0 == .strength }, "einen starken Zug", "starke Züge"),
            (kinds.count { $0 == .mistake }, "einen Fehler", "Fehler"),
            (kinds.count { $0 == .missedChance }, "eine verpasste Chance", "verpasste Chancen"),
            (kinds.count { $0 == .refinement }, "eine kleine Verbesserung", "kleine Verbesserungen"),
        ]
        let parts = groups.filter { $0.count > 0 }.map { $0.count == 1 ? $0.one : "\(Self.word($0.count)) \($0.many)" }
        return "Ich zeige dir \(parts.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))))."
    }

    /// Bis zwölf schreibt man Zahlen im Fließtext aus.
    private static func word(_ count: Int) -> String {
        let words = ["null", "ein", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf"]
        return words.indices.contains(count) ? words[count] : "\(count)"
    }

    @ViewBuilder private var closing: some View {
        CoachBubble(style: .large, mood: mood, title: "Das nimmst du mit") {
            CoachParagraphs(session.report?.training ?? "")
        }
        .environment(\.coachStage, figureStage)
        QuestionSection(session: session, isAsking: $isAsking)
    }

    // MARK: - Ein Zug

    @ViewBuilder private var step: some View {
        if let move = session.shownMove {
            MoveHeading(session: session, move: move)
            CoachBubble(style: .guide, mood: mood, title: session.bubbleTitle(moment)) {
                CoachParagraphs(moment?.message.text ?? "")
            }
            .environment(\.coachStage, figureStage)
            if let advice = session.betterAdvice { better(advice) }
            QuestionSection(session: session, isAsking: $isAsking)
        }
    }

    /// Die Frage nach dem besseren Zug ist eine Nachricht des Nutzers, der Coach antwortet darunter.
    /// Die Überschrift bleibt beim gespielten Zug, sonst bezöge sich die erste Nachricht plötzlich auf den besseren.
    private func better(_ advice: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SuggestedQuestion(text: Self.betterQuestion, isAsked: hasAskedForBetter) {
                withAnimation(.smooth(duration: 0.4)) {
                    hasAskedForBetter = true
                    showsBetter = true
                }
            }
            if hasAskedForBetter {
                CoachBubble(mood: .pleased) { CoachParagraphs(advice) }
                    // Erst wenn das Eingabefeld Platz gemacht hat, sonst liegen beide übereinander.
                    .transition(.fromCoach(isReduced: reduceMotion).animation(.smooth(duration: 0.25).delay(0.2)))
                Button(showsBetter ? "Gespielten Zug zeigen" : "Besseren Zug zeigen") {
                    withAnimation(.smooth(duration: 0.3)) { showsBetter.toggle() }
                }
                .buttonStyle(.compact)
                .onUserSide()
                .transition(.opacity.animation(.easeOut(duration: 0.2).delay(0.3)))
            }
        }
        .onGeometryChange(for: CGRect?.self) { [hasAskedForBetter] in
            hasAskedForBetter ? $0.frame(in: .drawerText) : nil
        } action: { answerFrame = $0 }
    }

    private static let betterQuestion = "Was wäre besser gewesen?"
}

extension Highlight.Kind {
    var title: String {
        switch self {
        case .mistake: "Hier ging etwas schief"
        case .missedChance: "Verpasste Chance"
        case .strength: "Starker Zug"
        case .refinement: "Kleine Verbesserung"
        }
    }

    var color: Color {
        switch self {
        case .mistake: .blunder
        case .missedChance: .mistake
        case .strength: .good
        case .refinement: .inkMuted
        }
    }

    var mood: CoachMood {
        switch self {
        case .mistake, .missedChance: .concerned
        case .strength: .pleased
        case .refinement: .calm
        }
    }
}
