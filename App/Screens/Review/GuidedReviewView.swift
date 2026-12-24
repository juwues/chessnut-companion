import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach führt durch die Partie: ein Gedanke je Schritt, ohne Zugtabelle.
struct GuidedReviewView: View {
    @Bindable var session: ReviewSession
    @Environment(\.dismiss) private var dismiss
    @State private var showsBetter = false
    /// Eingefroren beim Betreten eines Schritts, damit Claudes Fassung nicht beim Lesen den Text austauscht.
    @State private var moment: CoachMoment?

    var body: some View {
        Group {
            switch session.tour.stop {
            case .start: page { opening }
            case .end: page { closing }
            case .move:
                ReviewStage { ReviewBoard(session: session, moment: moment, showsBetter: showsBetter) } content: { step }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TourControls(session: session, finishTitle: "Fertig") { dismiss() }
        }
        .animation(.easeInOut(duration: 0.25), value: session.tour.stop)
        .screen()
        .navigationTitle("Mit dem Coach")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { session.requestReport() }
        .onDisappear { session.tour.restart() }
        .onChange(of: session.tour.stop, initial: true) {
            showsBetter = false
            moment = session.shownMoment
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content).padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Anfang und Ende

    @ViewBuilder private var opening: some View {
        CoachBubble(style: .large, mood: session.reportState == .loading ? .thinking : .calm, title: "Gehen wir deine Partie durch") {
            // Das kurze Fazit stand schon in der Übersicht, hier kommt nur Claudes ausführlicheres dazu.
            if let summary = session.claudeReport?.summary, summary != session.verdict?.text {
                Text(summary).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            Text(outlook).fixedSize(horizontal: false, vertical: true)
        }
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
            return "Mir ist kein Zug aufgefallen, über den wir sprechen müssten. Ohne „Nur Highlights“ gehen wir jeden Zug durch."
        }
        let groups: [(count: Int, one: String, many: String)] = [
            (kinds.count { $0 == .strength }, "einen starken Zug", "starke Züge"),
            (kinds.count { $0 == .mistake }, "einen Fehler", "Fehler"),
            (kinds.count { $0 == .missedChance }, "eine verpasste Chance", "verpasste Chancen"),
            (kinds.count { $0 == .refinement }, "eine kleine Verbesserung", "kleine Verbesserungen"),
        ]
        let parts = groups.filter { $0.count > 0 }.map { $0.count == 1 ? $0.one : "\($0.count) \($0.many)" }
        return "Ich zeige dir \(parts.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))))."
    }

    @ViewBuilder private var closing: some View {
        CoachBubble(style: .large, mood: .pleased, title: "Das nimmst du mit") {
            Text(session.report?.training ?? "").fixedSize(horizontal: false, vertical: true)
        }
        QuestionSection(session: session)
    }

    // MARK: - Ein Schritt

    @ViewBuilder private var step: some View {
        if let move = session.shownMove {
            MoveHeading(session: session, move: move, showsBetter: showsBetter)
            CoachBubble(style: .guide, mood: showsBetter ? .pleased : session.shownHighlight?.kind.mood ?? .calm, title: showsBetter ? nil : session.bubbleTitle(moment)) {
                Text((showsBetter ? session.reasonForBetterMove : moment?.message.text) ?? "").fixedSize(horizontal: false, vertical: true)
            }
            .animation(.easeInOut(duration: 0.25), value: showsBetter)
            if session.betterMove != nil {
                Button(showsBetter ? "Gespielten Zug zeigen" : "Besseren Zug zeigen") { showsBetter.toggle() }
                    .buttonStyle(.compact)
            }
            QuestionSection(session: session)
        }
    }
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
