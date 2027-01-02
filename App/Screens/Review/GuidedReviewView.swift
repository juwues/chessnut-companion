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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var model
    /// Was auf der Karte steht. Folgt dem Rundgang als Ganzes: Brett, Karte und Text lesen nur hier, nie direkt aus der Sitzung.
    @State private var page = Page()
    /// Bis die neue Seite steht, zählt kein weiterer Schritt.
    @State private var isTurning = false
    @State private var hasStarted = false
    /// Was der Nutzer zu diesem Zug gefragt hat. Frage und Antwort bleiben stehen, auch wenn das Brett zurückwechselt.
    @State private var asked: [AskedQuestion.Topic] = []
    /// Was an dem gespielten Zug schlecht war. Eigens festgehalten, damit die Fassung des Modells nicht beim Lesen den Text austauscht.
    @State private var flaw: CoachMoment?
    @State private var notice: Notice?
    /// Vom Nutzer umgeschaltet. Sonst zeigt das Brett, wovon zuletzt die Rede war.
    @State private var chosen: ReviewSession.Showing?
    @State private var newest: AskedQuestion?
    /// Lage der neuesten Frage auf der Karte, samt Antwort und allem darunter.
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
        /// Seine Miene in der noch offenen Aufgabe. Mit ihr beginnt er die Auflösung, also muss sie vorher feststehen.
        var searchMood: CoachMood?
    }

    /// Wie weit der Nutzer auf dieser Seite ist. Beim Blättern zu einem schon gelösten Fehler gibt es nichts zu melden.
    private struct Progress: Equatable {
        var turn: Int
        var state: Exercise.State?
    }

    private var mood: CoachMood {
        switch page.stop {
        case .start: .calm
        case .move: mood(page.exercise?.state)
        case .end: .pleased
        }
    }

    private func mood(_ state: Exercise.State?) -> CoachMood {
        switch state {
        case .checking: .thinking
        case .wrong, .unchecked: .concerned
        case .solved: .pleased
        // Freuen wäre hier unpassend: Der Nutzer liest gerade, was er übersehen hat.
        case .revealed: .calm
        case .searching, nil: page.highlight?.kind.mood ?? .calm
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
        if let search {
            var scene = session.scene(ply: page.ply, searching: search)
            // Beim Aufstellen zählen nur die leuchtenden Felder. Der Pfeil läse sich dort wie ein Zug, den man ausführen soll.
            if search.isOnBoard, search.state == .searching, model.hub.isSettingUp { scene.annotation.arrows = [] }
            return scene
        }
        return session.scene(ply: page.ply, moment: flaw ?? page.moment, showing)
    }

    var body: some View {
        let scene = scene
        let others = [ReviewSession.Showing.played, .better].map { session.scene(ply: page.ply, moment: page.moment, $0) }
        // Der Stapel hält die Leiste fest. Hinge sie direkt am Scrollbereich, blendete sie mit ihm über und blitzte dabei auf.
        ZStack {
            BoardDrawer(showsBoard: showsBoard, focus: scene.focus, rows: (others + [scene]).map { BoardWindow.rows(for: $0.focus) }.max() ?? 0,
                        bottom: session.side, page: AnyHashable(page.stop), answer: answerFrame, isPlayable: search != nil,
                        isAtBoard: search?.isOnBoard == true) {
                if showsBoard {
                    ReviewBoard(session: session, scene: scene, lit: search?.isOnBoard == true ? model.hub.litSquares : [],
                                legalMoves: { search?.legalMoves(from: $0) ?? [] }, onMove: search == nil ? nil : { search?.play($0) }, notice: $notice)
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
        .notice($notice)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            TourControls(session: session, isTurning: isTurning) { dismiss() }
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
        .onChange(of: scenePhase == .background) { _, isInBackground in search?.setInBackground(isInBackground) }
        .onChange(of: session.tour.stop) { _, stop in
            guard stop != page.stop else { return }
            releaseBoard()
            isTurning = true
            withAnimation(.page) { turnPage(to: stop) } completion: { isTurning = false }
        }
        .onChange(of: search?.isOnBoard == true) { _, isOnBoard in
            // Am echten Brett liegt das iPhone daneben und darf nicht ausgehen.
            UIApplication.shared.isIdleTimerDisabled = isOnBoard
        }
        .onChange(of: Progress(turn: page.turn, state: page.exercise?.state)) { old, new in
            guard old.turn == new.turn else { return }
            if search != nil { page.searchMood = mood(new.state) }
            guard let text = verdict(new.state) else { return }
            if case .solved = new.state { model.sounds.play(.solved) }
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
                    moment: session.shownMoment, advice: session.betterAdvice, exercise: stop == .end ? nil : exercise, formerMood: mood)
        if search != nil { page.searchMood = mood }
        // Antworten des Modells bleiben über die Seite hinaus erhalten, sie kosten jedes Mal eine Anfrage.
        asked = session.answers.filter { $0.ply == session.ply }.map { .coach($0.question) }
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
        CoachBubble(style: .summary, mood: mood, former: page.formerMood, title: "Das nimmst du mit") {
            // Das kurze Fazit stand schon in der Übersicht, hier kommt nur das ausführlichere des Modells dazu.
            if let summary = session.modelReport?.summary, summary != session.verdict?.text { CoachParagraphs(summary) }
            CoachParagraphs(session.report?.training ?? "")
        }
        .animation(.page, value: session.modelReport)
        if case .failed(let error) = session.reportState {
            ReportOutage(error: error) { session.requestReport() }
        }
        KeyPosition(session: session, moment: model.progress[session.record.id]?.moment).padding(.top, 8)
        // Mit dem Vorsatz im Kopf gleich weiter. Hauptaktion bleibt „Fertig“, sie führt zurück zu den Partiedetails.
        Button("Neue Partie") { model.path = [.newGame(session.record.kind)] }.buttonStyle(.secondary).padding(.top, 8)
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
                        ExerciseSection(exercise: exercise, mood: mood, former: page.formerMood).asSheet().transition(.page)
                    }
                }
                .animation(.page, value: exercise.isOver)
            } else {
                CoachBubble(mood: mood, former: page.formerMood, title: session.bubbleTitle(page.moment, highlight: page.highlight)) {
                    CoachParagraphs(page.moment?.message.text ?? "")
                }
                conversation(about: page.advice == nil ? [] : [.better])
            }
        }
    }

    @ViewBuilder private func solution(_ exercise: Exercise) -> some View {
        CoachBubble(mood: mood, former: page.searchMood ?? page.formerMood) { CoachParagraphs(verdict(exercise.state) ?? "") }
        boardSwitch
        conversation(about: [.flaw])
    }

    private func conversation(about own: [AskedQuestion.Topic]) -> some View {
        QuestionSection(session: session, ply: page.ply, own: own, asked: asked, newest: $newest, answerFrame: $answerFrame, stand: scene.stand) { topic in
            if !asked.contains(topic) { asked.append(topic) }
            // Die übrigen Antworten handeln vom gespielten Zug, also gehört er dazu aufs Brett.
            chosen = topic == .better ? .better : .played
            // Bis der Nutzer fragt, ist die Fassung des Modells oft schon da.
            if topic == .flaw { flaw = session.shownMoment ?? page.moment }
        } ownAnswer: { topic in
            switch topic {
            case .better:
                // Kein Lachen: Es geht darum, was der Nutzer verpasst hat.
                CoachBubble { CoachParagraphs(page.advice ?? "") }
                boardSwitch
            case .flaw:
                CoachBubble(mood: page.highlight?.kind.mood ?? .concerned, title: session.bubbleTitle(flaw, highlight: page.highlight)) { CoachParagraphs(flaw?.message.text ?? "") }
            case .coach: EmptyView()
            }
        }
    }

    /// Wechselt zwischen dem gespielten und dem besseren Zug. Hat der Nutzer einen anderen guten gefunden, kommt vorher noch der stärkste.
    private var boardSwitch: some View {
        let isOther = if case .line(let moves) = showing { moves.last != page.exercise?.best } else { false }
        return MoveSwitch(onward: isOther ? "Stärksten Zug zeigen" : showing == .played ? "Besseren Zug zeigen" : nil) {
            chosen = isOther || showing == .played ? .better : .played
        }
    }
}

/// Die Stellung, an der die Partie hing, klein unter dem Vorsatz: So bleibt ein Bild zu dem Satz. Hing sie an keinem einzelnen Zug, die letzte.
private struct KeyPosition: View {
    var session: ReviewSession
    var moment: DecisiveMoment?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let title = moment?.text(for: session.side) ?? "Schlussstellung"
        let ply = moment.map { $0.ply + 1 } ?? session.game.moves.count
        let position = session.position(at: ply), played = ply > 0 ? session.game.moves[ply - 1] : nil
        let wording = played.map { MoveWording($0).text }
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            BoardView(placement: position.placement, bottom: session.side, lastMove: played?.move, checkedKing: position.checkedKing)
                .boardFrame(rim: 6)
                .frame(width: isStacked ? 240 : 156)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if let wording { Text(wording).font(.subheadline).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, wording].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("entscheidende-stellung")
    }
}

extension View {
    /// Deckender Grund für `AnyTransition.page`. Er reicht über den ganzen Schirm, auch wenn der neue Inhalt kürzer ist,
    /// und bis an die Kanten, denn so weit rollen die Fragen.
    fileprivate func asSheet() -> some View {
        background(alignment: .top) { Color.ground.containerRelativeFrame(.vertical).padding(.horizontal, -16) }.compositingGroup()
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
        case .mistake: .concerned
        // Hier ging nichts kaputt, es lag nur mehr drin. Staunen macht neugierig, Sorge klänge nach einem Patzer.
        case .missedChance: .surprised
        case .strength: .pleased
        case .refinement: .calm
        }
    }
}
