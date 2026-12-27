import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach führt durch die Highlights der Partie: ein Gedanke je Zug, ohne Zugtabelle.
///
/// Anfang und Ende füllen den Bildschirm. Dazwischen bleiben Brett und Karte stehen, nur ihr Inhalt wechselt.
struct GuidedReviewView: View {
    @Bindable var session: ReviewSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Was auf der Karte steht. Folgt dem Rundgang als Ganzes: Brett, Karte und Text lesen nur hier, nie direkt aus der Sitzung.
    @State private var page = Page()
    /// Der Nutzer hat nach dem besseren Zug gefragt. Frage und Antwort bleiben stehen, auch wenn das Brett zurückwechselt.
    @State private var hasAskedForBetter = false
    @State private var showsBetter = false
    @State private var newest: AskedQuestion?
    /// Lage der neuesten Frage samt Antwort auf der Karte.
    @State private var answerFrame: CGRect?

    /// Eine Seite des Rundgangs, festgehalten beim Betreten. So beschreibt die alte Seite beim Überblenden weiter ihren
    /// eigenen Zug, und Claudes Fassung tauscht nicht beim Lesen den Text aus.
    private struct Page {
        var stop = ReviewTour.Stop.start
        /// Zählt die Wechsel, damit die neuere Seite oben liegt.
        var turn = 0
        var ply = 0
        var move: ReviewedMove?
        var highlight: Highlight?
        var moment: CoachMoment?
        var advice: String?
        /// Miene des Coachs auf der Seite davor. Mit ihr beginnt er hier.
        var formerMood = CoachMood.calm
    }

    private var mood: CoachMood {
        switch page.stop {
        case .start: session.reportState == .loading ? .thinking : .calm
        case .move: page.highlight?.kind.mood ?? .calm
        case .end: .pleased
        }
    }

    var body: some View {
        let played = session.focus(ply: page.ply, moment: page.moment, showsBetter: false)
        let better = session.focus(ply: page.ply, moment: page.moment, showsBetter: true)
        // Der Stapel hält die Leiste fest. Hinge sie direkt am Scrollbereich, blendete sie mit ihm über und blitzte dabei auf.
        ZStack {
            BoardDrawer(showsBoard: showsBoard, focus: showsBetter ? better : played,
                        rows: max(BoardWindow.rows(for: played), BoardWindow.rows(for: better)),
                        bottom: session.side, page: AnyHashable(page.stop), answer: answerFrame) {
                if showsBoard { ReviewBoard(session: session, ply: page.ply, moment: page.moment, showsBetter: showsBetter) }
            } content: {
                // Übereinander statt untereinander, sonst schöbe der alte Text den neuen beim Wechsel nach unten.
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 16) {
                        switch page.stop {
                        case .start: opening
                        case .end: closing
                        case .move: step
                        }
                    }
                    // Die Seite blendet als Ganzes über. Nichts darin bewegt sich einzeln. Der Coach regt erst danach sein Gesicht.
                    // Der Grund reicht über den ganzen Schirm, auch wenn die neue Seite kürzer ist.
                    .background(alignment: .top) { Color.ground.containerRelativeFrame(.vertical) }
                    .compositingGroup()
                    .id(page.stop)
                    .zIndex(Double(page.turn))
                    .transition(.page)
                }
            }
            // Als ein Bild, sonst schimmert beim Überblenden das ganze Brett durch die Karte.
            .compositingGroup()
            .id(showsBoard)
            .transition(.opacity)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            TourControls(session: session, finishTitle: "Fertig") { dismiss() }
        }
        .screen()
        .navigationTitle("Mit dem Coach")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let progress = session.tour.highlightProgress {
                // Statt `navigationSubtitle`: Dessen Grau ist über dem unscharfen Brett zu schwach und lässt sich nicht ändern.
                ToolbarItem(placement: .subtitle) { Text(progress).font(.caption).foregroundStyle(Color.ink) }
            }
        }
        .onAppear {
            // Hier geht es immer nur um erwähnenswerte Züge, gute wie schlechte. Alle zeigt die vollständige Analyse.
            session.tour.highlightsOnly = true
            session.requestReport()
        }
        .onDisappear { session.tour.restart() }
        .onChange(of: session.tour.stop, initial: true) { _, stop in
            withAnimation(.page) {
                page = Page(stop: stop, turn: page.turn + 1, ply: session.ply, move: session.shownMove, highlight: session.shownHighlight,
                            moment: session.shownMoment, advice: session.betterAdvice, formerMood: mood)
                showsBetter = false
                hasAskedForBetter = false
                newest = nil
                answerFrame = nil
            }
        }
    }

    private var showsBoard: Bool { if case .move = page.stop { true } else { false } }

    // MARK: - Anfang und Ende

    @ViewBuilder private var opening: some View {
        CoachBubble(style: .large, mood: mood, former: page.formerMood, title: "Gehen wir deine Partie durch") {
            // Das kurze Fazit stand schon in der Übersicht, hier kommt nur Claudes ausführlicheres dazu.
            if let summary = session.claudeReport?.summary, summary != session.verdict?.text {
                CoachParagraphs(summary)
            }
            Text(outlook).fixedSize(horizontal: false, vertical: true)
        }
        .animation(.page, value: session.claudeReport)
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
        CoachBubble(style: .large, mood: mood, former: page.formerMood, title: "Das nimmst du mit") {
            CoachParagraphs(session.report?.training ?? "")
        }
    }

    // MARK: - Ein Zug

    @ViewBuilder private var step: some View {
        if let move = page.move {
            MoveHeading(session: session, move: move, highlight: page.highlight)
            CoachBubble(mood: mood, former: page.formerMood, title: session.bubbleTitle(page.moment, highlight: page.highlight)) {
                CoachParagraphs(page.moment?.message.text ?? "")
            }
            VStack(alignment: .leading, spacing: 8) {
                if let advice = page.advice { better(advice) }
                // Die Antworten handeln vom gespielten Zug, also gehört er dazu aufs Brett.
                QuestionSection(session: session, ply: page.ply, newest: $newest, answerFrame: $answerFrame) { showsBetter = false }
            }
        }
    }

    /// Die Frage nach dem besseren Zug ist eine Nachricht des Nutzers, der Coach antwortet darunter.
    /// Die Überschrift bleibt beim gespielten Zug, sonst bezöge sich die erste Nachricht plötzlich auf den besseren.
    private func better(_ advice: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SuggestedQuestion(text: Self.betterQuestion, isAsked: hasAskedForBetter) {
                withAnimation(reduceMotion ? nil : .page) {
                    newest = AskedQuestion(ply: page.ply)
                    answerFrame = nil
                    hasAskedForBetter = true
                    showsBetter = true
                }
            }
            if hasAskedForBetter {
                VStack(alignment: .leading, spacing: 16) {
                    CoachBubble(mood: .pleased) { CoachParagraphs(advice) }
                    Button(showsBetter ? "Gespielten Zug zeigen" : "Besseren Zug zeigen") { showsBetter.toggle() }
                        .buttonStyle(.compact)
                        .onUserSide()
                }
                .transition(.answer)
            }
        }
        .reportsFrame(to: $answerFrame, when: newest == AskedQuestion(ply: page.ply))
        .padding(.bottom, hasAskedForBetter ? 8 : 0)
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
