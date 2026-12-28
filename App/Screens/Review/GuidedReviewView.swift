import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Der Coach führt durch die Highlights der Partie: ein Gedanke je Zug, ohne Zugtabelle. Zu Fehlern sucht der Nutzer erst selbst
/// den besseren Zug, dann wird erklärt.
///
/// Zwischen den Highlights bleiben Brett und Karte stehen, nur ihr Inhalt wechselt. Das Ende füllt den Bildschirm.
struct GuidedReviewView: View {
    @Bindable var session: ReviewSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    /// Was auf der Karte steht. Folgt dem Rundgang als Ganzes: Brett, Karte und Text lesen nur hier, nie direkt aus der Sitzung.
    @State private var page = Page()
    @State private var hasStarted = false
    /// Der Nutzer hat gefragt. Frage und Antwort bleiben stehen, auch wenn das Brett zurückwechselt.
    @State private var hasAskedForBetter = false
    /// Was an dem gespielten Zug schlecht war. Eigens festgehalten, damit die Fassung des Modells nicht beim Lesen den Text austauscht.
    @State private var flaw: CoachMoment?
    /// Vom Nutzer umgeschaltet. Sonst zeigt das Brett, wovon zuletzt die Rede war.
    @State private var chosen: ReviewSession.Showing?
    @State private var newest: AskedQuestion?
    /// Lage der neuesten Frage samt Antwort auf der Karte.
    @State private var answerFrame: CGRect?

    /// Eine Seite des Rundgangs, festgehalten beim Betreten. So beschreibt die alte Seite beim Überblenden weiter ihren
    /// eigenen Zug, und die Fassung des Modells tauscht nicht beim Lesen den Text aus.
    private struct Page {
        var stop = ReviewTour.Stop.start
        /// Zählt die Wechsel, damit die neuere Seite oben liegt.
        var turn = 0
        var ply = 0
        var move: ReviewedMove?
        var highlight: Highlight?
        var moment: CoachMoment?
        var advice: String?
        var exercise: Exercise?
        /// Miene des Coachs auf der Seite davor. Mit ihr beginnt er hier.
        var formerMood = CoachMood.calm
        /// Der Fehler war beim Betreten schon besprochen.
        var wasSolved = false
    }

    /// Wie weit der Nutzer auf dieser Seite ist. Beim Blättern zu einem schon gelösten Fehler gibt es nichts zu melden.
    private struct Progress: Equatable {
        var turn: Int
        var state: Exercise.State?
    }

    private var mood: CoachMood {
        switch page.stop {
        case .start: .calm
        case .move:
            switch page.exercise?.state {
            case .solved: .pleased
            // Freuen wäre hier unpassend: Der Nutzer liest gerade, was er übersehen hat.
            case .revealed: .calm
            case .searching, .checking, .wrong, .unchecked, nil: page.highlight?.kind.mood ?? .calm
            }
        case .end: .pleased
        }
    }

    /// Der Nutzer sucht noch.
    private var search: Exercise? { page.exercise.flatMap { $0.isOver ? nil : $0 } }

    private var showing: ReviewSession.Showing {
        if let chosen { return chosen }
        return switch page.exercise?.state {
        case .solved(let move, _): .attempt(move)
        case .revealed: .better
        case .searching, .checking, .wrong, .unchecked, nil: .played
        }
    }

    private var scene: BoardScene {
        if let search { return session.scene(ply: page.ply, searching: search) }
        return session.scene(ply: page.ply, moment: flaw ?? page.moment, showing)
    }

    var body: some View {
        let scene = scene
        let others = [ReviewSession.Showing.played, .better].map { session.scene(ply: page.ply, moment: page.moment, $0) }
        // Der Stapel hält die Leiste fest. Hinge sie direkt am Scrollbereich, blendete sie mit ihm über und blitzte dabei auf.
        ZStack {
            BoardDrawer(showsBoard: showsBoard, focus: scene.focus, rows: (others + [scene]).map { BoardWindow.rows(for: $0.focus) }.max() ?? 0,
                        bottom: session.side, page: AnyHashable(page.stop), answer: answerFrame, isPlayable: search != nil) {
                if showsBoard {
                    ReviewBoard(session: session, scene: scene, lit: search?.isOnBoard == true ? model.hub.litSquares : [],
                                legalMoves: { search?.legalMoves(from: $0) ?? [] }, onMove: search == nil ? nil : { search?.play($0) })
                        .overlay {
                            // Nach einem Fehlversuch genügt es, wieder aufs Brett zu tippen.
                            if let search, search.isRejected { Color.clear.contentShape(Rectangle()).onTapGesture { search.retry() } }
                        }
                }
            } content: {
                // Übereinander statt untereinander, sonst schöbe der alte Text den neuen beim Wechsel nach unten.
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 16) {
                        switch page.stop {
                        // Nur für einen Moment: Der Rundgang beginnt beim ersten Highlight.
                        case .start: EmptyView()
                        case .end: closing
                        case .move: step
                        }
                    }
                    // Die Seite blendet als Ganzes über. Nichts darin bewegt sich einzeln. Der Coach regt erst danach sein Gesicht.
                    .asSheet()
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
            TourControls(session: session, hasClosingPage: true, finishTitle: "Fertig") { dismiss() }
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
            // Wer aus einer hier begonnenen Partie zurückkommt, ist noch an derselben Stelle.
            guard !hasStarted else { return }
            hasStarted = true
            // Hier geht es immer nur um erwähnenswerte Züge, gute wie schlechte. Alle zeigt die vollständige Analyse.
            session.tour.restartAtHighlight()
            session.requestReport()
            turnPage(to: session.tour.stop)
        }
        .onDisappear { releaseBoard() }
        .onChange(of: session.tour.stop) { _, stop in
            guard stop != page.stop else { return }
            releaseBoard()
            withAnimation(.page) { turnPage(to: stop) }
        }
        .onChange(of: search?.isOnBoard == true) { _, isOnBoard in
            // Am echten Brett liegt das iPhone daneben und darf nicht ausgehen.
            UIApplication.shared.isIdleTimerDisabled = isOnBoard
        }
        .onChange(of: Progress(turn: page.turn, state: page.exercise?.state)) { old, new in
            guard old.turn == new.turn, let text = verdict(new.state) else { return }
            AccessibilityNotification.Announcement("Coach: \(text)").post()
        }
        .sensoryFeedback(.success, trigger: Progress(turn: page.turn, state: page.exercise?.state)) { old, new in
            if old.turn == new.turn, case .solved = new.state { true } else { false }
        }
    }

    private var showsBoard: Bool { if case .move = page.stop { true } else { false } }

    private func turnPage(to stop: ReviewTour.Stop) {
        let exercise = session.exercise(at: session.ply)
        page = Page(stop: stop, turn: page.turn + 1, ply: session.ply, move: session.shownMove, highlight: session.shownHighlight,
                    moment: session.shownMoment, advice: session.betterAdvice, exercise: stop == .end ? nil : exercise, formerMood: mood,
                    wasSolved: exercise?.isOver == true)
        hasAskedForBetter = false
        flaw = nil
        chosen = nil
        newest = nil
        answerFrame = nil
    }

    private func releaseBoard() {
        guard let exercise = page.exercise, exercise.isOnBoard else { return }
        exercise.leaveBoard()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func verdict(_ state: Exercise.State?) -> String? {
        switch state {
        case .wrong(_, let message), .solved(_, let message): message.text
        case .revealed: page.advice
        case .searching, .checking, .unchecked, nil: nil
        }
    }

    // MARK: - Ende

    @ViewBuilder private var closing: some View {
        CoachBubble(style: .large, mood: mood, former: page.formerMood, title: "Das nimmst du mit") {
            // Das kurze Fazit stand schon in der Übersicht, hier kommt nur das ausführlichere des Modells dazu.
            if let summary = session.modelReport?.summary, summary != session.verdict?.text { CoachParagraphs(summary) }
            CoachParagraphs(session.report?.training ?? "")
        }
        .animation(.page, value: session.modelReport)
        if case .failed(let error) = session.reportState {
            ReportOutage(error: error) { session.requestReport() }
        }
    }

    // MARK: - Ein Zug

    @ViewBuilder private var step: some View {
        if let move = page.move {
            MoveHeading(session: session, move: move, highlight: page.highlight)
            if let exercise = page.exercise {
                // Aufgabe und Auflösung wechseln wie zwei Seiten.
                ZStack(alignment: .topLeading) {
                    if exercise.isOver {
                        VStack(alignment: .leading, spacing: 16) { solution(exercise) }.asSheet().zIndex(1).transition(.page)
                    } else {
                        ExerciseSection(exercise: exercise, former: page.formerMood).asSheet().transition(.page)
                    }
                }
                .animation(.page, value: exercise.isOver)
            } else {
                CoachBubble(mood: mood, former: page.formerMood, title: session.bubbleTitle(page.moment, highlight: page.highlight)) {
                    CoachParagraphs(page.moment?.message.text ?? "")
                }
                VStack(alignment: .leading, spacing: 8) {
                    if let advice = page.advice {
                        ownQuestion("Was wäre besser gewesen?", .better, isAsked: hasAskedForBetter) {
                            hasAskedForBetter = true
                            chosen = .better
                        } answer: {
                            CoachBubble(mood: .pleased) { CoachParagraphs(advice) }
                            boardSwitch
                        }
                    }
                    questions
                }
            }
        }
    }

    @ViewBuilder private func solution(_ exercise: Exercise) -> some View {
        CoachBubble(mood: mood, former: page.wasSolved ? page.formerMood : .concerned) { CoachParagraphs(verdict(exercise.state) ?? "") }
        boardSwitch
        VStack(alignment: .leading, spacing: 8) {
            ownQuestion("Was ging bei meinem Zug schief?", .flaw, isAsked: flaw != nil) {
                // Bis der Nutzer fragt, ist die Fassung des Modells oft schon da.
                flaw = session.shownMoment ?? page.moment
                chosen = .played
            } answer: {
                CoachBubble(mood: .concerned, title: session.bubbleTitle(flaw, highlight: page.highlight)) { CoachParagraphs(flaw?.message.text ?? "") }
            }
            questions
        }
    }

    @ViewBuilder private var questions: some View {
        // Die Antworten handeln vom gespielten Zug, also gehört er dazu aufs Brett.
        QuestionSection(session: session, ply: page.ply, newest: $newest, answerFrame: $answerFrame) { chosen = .played }
        ContinueButton(session: session, stand: scene.stand).onUserSide()
    }

    /// Wechselt zwischen dem gespielten und dem besseren Zug. Hat der Nutzer einen anderen guten gefunden, kommt vorher noch der stärkste.
    private var boardSwitch: some View {
        let isOther = if case .line(let moves) = showing { moves.last != page.exercise?.best } else { false }
        return Button(isOther ? "Stärksten Zug zeigen" : showing == .played ? "Besseren Zug zeigen" : "Gespielten Zug zeigen") {
            chosen = isOther || showing == .played ? .better : .played
        }
        .buttonStyle(.compact)
        .onUserSide()
    }

    /// Eine Frage, die die App selbst beantwortet: eine Nachricht des Nutzers, der Coach antwortet darunter.
    /// Die Überschrift bleibt beim gespielten Zug, sonst bezöge sich die erste Nachricht plötzlich auf den besseren.
    private func ownQuestion(_ text: String, _ topic: AskedQuestion.Topic, isAsked: Bool, ask: @escaping () -> Void,
                             @ViewBuilder answer: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SuggestedQuestion(text: text, isAsked: isAsked) {
                withAnimation(reduceMotion ? nil : .page) {
                    newest = AskedQuestion(ply: page.ply, topic: topic)
                    answerFrame = nil
                    ask()
                }
            }
            if isAsked { VStack(alignment: .leading, spacing: 16, content: answer).transition(.answer) }
        }
        .reportsFrame(to: $answerFrame, when: newest == AskedQuestion(ply: page.ply, topic: topic))
        .padding(.bottom, isAsked ? 8 : 0)
    }
}

extension View {
    /// Deckender Grund für `AnyTransition.page`. Er reicht über den ganzen Schirm, auch wenn der neue Inhalt kürzer ist.
    fileprivate func asSheet() -> some View {
        background(alignment: .top) { Color.ground.containerRelativeFrame(.vertical) }.compositingGroup()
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
