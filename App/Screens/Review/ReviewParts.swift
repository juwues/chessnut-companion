import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

// Bausteine, die sich vollständige und geführte Analyse teilen.

/// Was das Brett zeigt: eine Stellung und was darin eingezeichnet ist.
struct BoardScene: Hashable {
    /// Stellung in der Partie oder daneben. So lässt sich sagen, was ein Zug von der nächsten entfernt ist.
    struct Stand: Hashable {
        var ply: Int
        var showing = ReviewSession.Showing.played

        /// Lage vor dem Zug, der hierher geführt hat.
        var before: Stand {
            if case .line(let moves) = showing, moves.count > 1 { return Stand(ply: ply, showing: .line(moves.dropLast())) }
            return Stand(ply: max(0, ply - 1))
        }
    }

    var stand: Stand
    var annotation = BoardAnnotation.none
    /// Felder, die im Blick bleiben, wenn die Karte einen Teil des Bretts verdeckt: das wichtigste zuerst.
    var focus: [Square] = []
}

extension ReviewSession {
    /// `question`: wovon Jess zuletzt gesprochen hat.
    func scene(ply: Int, moment: CoachMoment?, _ showing: Showing = .played, about question: ReviewQuestion? = nil) -> BoardScene {
        let stand = BoardScene.Stand(ply: ply, showing: showing)
        guard let move = move(to: stand) else { return BoardScene(stand: stand) }
        guard showing == .played else {
            return BoardScene(stand: stand, annotation: BoardAnnotation(arrows: [.init(from: move.from, to: move.to, tone: .good)]), focus: [move.to, move.from])
        }
        let drawing = moment?.message.annotation ?? .none
        // Nicht jede Antwort zeichnet etwas ein, dann bleibt die Zeichnung zum Zug stehen.
        let answer = self.drawing(for: question, at: ply)
        return BoardScene(stand: stand, annotation: answer == .none ? drawing : answer,
                          focus: [move.to, move.from] + drawing.arrows.flatMap { [$0.to, $0.from] } + drawing.marks.map(\.square))
    }

    /// Was eine Antwort auf dem Brett zeigt, solange dort der gespielte Zug steht.
    func drawing(for question: ReviewQuestion?, at ply: Int) -> BoardAnnotation {
        switch question {
        case .reply: reply(at: ply)?.annotation ?? .none
        case .coach(let question): answer(to: question, at: ply)?.message?.annotation ?? .none
        case .better, .flaw, nil: .none
        }
    }

    /// Solange der Nutzer den besseren Zug sucht: die Lage davor mit dem Fehler als Pfeil, nach einem Versuch dessen Folgen.
    func scene(ply: Int, searching exercise: Exercise) -> BoardScene {
        let played = game.moves[ply - 1].move
        let mistake = BoardAnnotation(arrows: [.init(from: played.from, to: played.to, tone: .bad)], marks: exercise.hint?.annotation.marks ?? [])
        var scene = BoardScene(stand: BoardScene.Stand(ply: ply - 1), annotation: mistake, focus: [played.to, played.from])
        switch exercise.state {
        case .searching, .solved, .revealed: break
        case .checking(let move), .unchecked(let move): scene = BoardScene(stand: .init(ply: ply, showing: .attempt(move)), focus: scene.focus)
        case .wrong(let move, let message):
            scene = BoardScene(stand: .init(ply: ply, showing: .attempt(move)), annotation: message.annotation, focus: scene.focus)
        }
        return scene
    }

    fileprivate func move(to stand: BoardScene.Stand) -> ChessMove? {
        guard stand.ply > 0 else { return nil }
        return switch stand.showing {
        case .played: game.moves[stand.ply - 1].move
        case .better: betterMove(at: stand.ply)
        case .line(let moves): moves.last
        }
    }
}

/// Bei einem Sprung steht erst die Lage davor auf dem Brett, dann wird der Zug gespielt: So sieht man ihn, statt ihn zu suchen.
struct ReviewBoard: View {
    /// Lesetempo: So lange steht die Lage vor dem Zug still, damit man sieht, was er verändert.
    private static let look = Duration.milliseconds(600)
    /// Kommt das Brett gerade erst ins Bild, braucht das Auge länger.
    private static let firstLook = Duration.milliseconds(900)

    var session: ReviewSession
    /// Eigens übergeben, damit ein Brett beim Ausblenden nicht schon zur nächsten Szene springt.
    var scene: BoardScene
    var lit: Set<Square> = []
    var legalMoves: (Square) -> [ChessMove] = { _ in [] }
    /// Gesetzt, wenn auf dem Brett gezogen werden darf.
    var onMove: ((ChessMove) -> Void)?
    /// Hier steht dann, warum ein Zug nicht geht.
    var notice: Binding<Notice?> = .constant(nil)

    @State private var shown: BoardScene.Stand?
    /// Pfeile erscheinen erst, wenn der Zug steht. Auch gezogen wird erst dann.
    @State private var isSettled = true
    @State private var promotions: [ChessMove] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model

    private var target: BoardScene.Stand { scene.stand }

    var body: some View {
        // Ein einziges Brett für alle Lagen, sonst glitten die Figuren nicht von einer zur nächsten.
        let now = shown ?? (reduceMotion ? target : target.before)
        let isReady = isSettled && now == target
        BoardView(placement: session.position(at: now.ply, now.showing).placement, bottom: session.side, lastMove: session.move(to: now),
                  lit: lit, annotation: isReady ? scene.annotation : .none,
                  legalMoves: { isReady ? legalMoves($0) : [] }, onMove: input,
                  onRefused: { if isReady { explain($0, $1, in: session.position(at: now.ply, now.showing)) } },
                  onSettled: { if shown == target { isSettled = true } })
            .task(id: target) { await play(to: target) }
            .promotionSheet($promotions, choose: make)
    }

    private var input: ((Square, Square) -> Void)? {
        guard onMove != nil else { return nil }
        return { move($0, $1) }
    }

    private func move(_ from: Square, _ to: Square) {
        let options = legalMoves(from).filter { $0.to == to }
        if options.count > 1 { promotions = options } else if let move = options.first { make(move) }
    }

    private func explain(_ from: Square, _ to: Square?, in game: ChessGame) {
        if onMove != nil, let refusal = MoveRefusal(from: from, to: to, in: game) { notice.wrappedValue = .refusal(refusal) }
    }

    private func make(_ move: ChessMove) {
        notice.wrappedValue = nil
        var position = session.position(at: target.ply, target.showing)
        if let played = try? position.play(move) { model.sounds.play(SoundCue(played)) }
        // Sofort, sonst spränge eine gezogene Figur erst zurück.
        shown = if case .line(let moves) = target.showing {
            BoardScene.Stand(ply: target.ply, showing: .line(moves + [move]))
        } else {
            BoardScene.Stand(ply: target.ply + 1, showing: .attempt(move))
        }
        onMove?(move)
    }

    private func fen(_ stand: BoardScene.Stand) -> String { session.position(at: stand.ply, stand.showing).fen }

    private func play(to target: BoardScene.Stand) async {
        // Steht sie schon da, gleitet nichts, und das Brett meldet auch kein Ende. Wer selbst den Zug aus der Partie macht,
        // landet in derselben Stellung, nur unter anderem Namen.
        guard !reduceMotion, fen(shown ?? target.before) != fen(target) else {
            shown = target
            isSettled = true
            return
        }
        isSettled = false
        let isStep = shown == target.before || shown?.before == target
        if target.ply > 0, !isStep {
            let pause = shown == nil ? Self.firstLook : Self.look
            shown = target.before
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
        }
        // Weiter geht es, wenn `BoardView` den Zug zu Ende gespielt hat.
        shown = target
    }
}

extension ReviewSession {
    /// Nichts, was schon als Überschrift über dem Zug steht.
    func bubbleTitle(_ moment: CoachMoment?, highlight: Highlight?) -> String? {
        guard let title = moment?.title, !title.isEmpty, title != highlight?.kind.title else { return nil }
        return title
    }
}

/// Wer hat was gezogen, und wie gut war das.
struct MoveHeading: View {
    var session: ReviewSession
    var move: ReviewedMove
    /// Eigens übergeben: Beim Wechsel ist die alte Seite noch kurz zu sehen und darf nicht schon den neuen Zug beschreiben.
    var highlight: Highlight?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            MoveLabel(MoveWording(session.game.moves[move.ply]), detail: "Zug \(session.game.moves[move.ply].number)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var caption: String {
        if let highlight { return highlight.kind.title }
        return "\(session.record.name(of: move.side)): \(move.judgement.title)"
    }

    var color: Color {
        highlight?.kind.color ?? move.judgement.color ?? .inkMuted
    }
}

/// Untere Leiste der Besprechung: links ein Highlight zurück, sobald es eines gibt, rechts die Hauptaktion. Nach dem letzten folgt der Abschluss.
/// „Zurück“ heißt hier nichts: So heißt schon der Pfeil oben, und der verlässt die Seite.
struct TourControls: View {
    var session: ReviewSession
    /// Die Seite wechselt gerade. Ein weiterer Tipp zählt erst, wenn sie steht, sonst überspringt man eine und sieht drei Texte übereinander.
    var isTurning = false
    var finish: () -> Void

    var body: some View {
        let tour = session.tour
        HStack(spacing: 8) {
            if tour.previous != nil {
                Button("Vorheriges") { go { session.tour.goBack() } }
                    .buttonStyle(.secondary)
                    .accessibilityLabel("Vorheriges Highlight")
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .containerRelativeFrame(.horizontal) { width, _ in width * 0.35 }
            }
            if tour.next == nil {
                Button("Fertig") { go(finish) }.buttonStyle(.primary)
            } else {
                Button { go { session.tour.advance() } } label: {
                    // Zwei überblendete Beschriftungen wären kurz unleserlich.
                    Text(tour.next == .end ? "Zum Abschluss" : "Nächstes Highlight").contentTransition(.identity).transaction { $0.animation = nil }
                }
                .buttonStyle(.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .bottomBar()
    }

    /// Gesperrt aussehen sollen die Knöpfe dabei nicht, sonst flackerte die Leiste bei jedem Schritt.
    private func go(_ action: () -> Void) { if !isTurning { action() } }
}

/// Warum die ausführlichen Erklärungen fehlen, in beiden Analysen gleich.
struct ReportOutage: View {
    var error: CoachError
    var retry: () -> Void

    var body: some View {
        HStack {
            Text(error.fallbackText).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
            if error.canRetry {
                Spacer()
                Button("Noch einmal", action: retry).buttonStyle(.compact)
            }
        }
    }
}

/// Führt von einem anderen Zug zurück zu dem, was gespielt wurde. Dasselbe Zeichen wie beim Zurücknehmen in der Partie.
struct ReturnLabel: View {
    var title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.uturn.backward").accessibilityHidden(true)
            Text(title)
        }
    }
}

/// Wechselt auf dem Brett zwischen dem gespielten Zug und einem anderen, unter der Antwort von Jess.
struct MoveSwitch: View {
    /// Welchen anderen Zug der Knopf zeigt. `nil`: Es geht zurück zum gespielten.
    var onward: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            // Beim Fragen wechselt die Beschriftung mit. Überblendet stünden beide kurz unleserlich übereinander.
            Group {
                if let onward { Text(onward) } else { ReturnLabel("Zurück zum gespielten Zug") }
            }
            .transition(.identity)
            .transaction { $0.animation = nil }
        }
        .buttonStyle(.compact)
        .onUserSide()
    }
}

/// Eine Frage des Nutzers zum gezeigten Zug.
struct AskedQuestion: Equatable {
    var ply: Int
    var topic: ReviewQuestion
}

/// Das Gespräch zum gezeigten Zug: oben, was der Nutzer gefragt hat, je mit Antwort, darunter in einer Reihe, was er noch fragen kann, und zuletzt auf Wunsch „Ab hier weiterspielen“.
struct QuestionSection<Own: View>: View {
    var session: ReviewSession
    /// Stellung, zu der die Fragen gehören.
    var ply: Int
    /// Nach einer Aufgabe steht der bessere Zug schon da.
    var knowsBetter = false
    /// Was der Nutzer hier schon gefragt hat, in seiner Reihenfolge. Ein Wert, damit die alte Seite beim Überblenden ihre Antworten behält.
    var asked: [ReviewQuestion]
    /// Zuletzt angetippte Frage. Nur ihrer Antwort fährt die Karte nach.
    @Binding var newest: AskedQuestion?
    /// Lage der neuesten Frage auf der Karte, samt Antwort und allem darunter.
    @Binding var answerFrame: CGRect?
    /// Stellung auf dem Brett, ab der sich weiterspielen lässt. `nil`, wo es den Knopf dafür schon gibt.
    var stand: BoardScene.Stand?
    var onAsk: (ReviewQuestion) -> Void
    /// Antwort auf die Fragen nach dem besseren und dem gespielten Zug.
    @ViewBuilder var ownAnswer: (ReviewQuestion) -> Own
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var spoken: ReviewQuestion?
    @Namespace private var questions

    /// Verbindet den angetippten Knopf mit seiner Nachricht. Die Runde gehört dazu, sonst wanderten auch die übrigen Knöpfe.
    private struct Match: Hashable {
        var topic: ReviewQuestion
        var round: Int
    }

    var body: some View {
        let open = session.openQuestions(at: ply, asked: asked, knowsBetter: knowsBetter)
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(asked.enumerated()), id: \.element) { round, topic in
                // Nicht in einem gemeinsamen Stapel, sonst erschienen beide nur zusammen.
                UserBubble(text: session.text(of: topic, at: ply))
                    .matchedGeometryEffect(id: Match(topic: topic, round: round), in: questions, properties: .position, anchor: .trailing)
                    .accessibilityFocused($spoken, equals: topic)
                    // Der angetippte Knopf ist weg. VoiceOver liest bei der Nachricht weiter, die Antwort folgt darauf.
                    .onAppear { if newest?.topic == topic { spoken = topic } }
                    .anchorPreference(key: NewestQuestion.self, value: .bounds) { newest == AskedQuestion(ply: ply, topic: topic) ? $0 : nil }
                    // Sofort deckend: Der Knopf wird zur Nachricht und rückt nur noch an seinen Platz.
                    .transition(.identity)
                VStack(alignment: .leading, spacing: 0) { answer(to: topic) }
                    .padding(.bottom, 8)
                    .transition(.answer)
            }
            // Was als Nächstes möglich ist, weicht sofort und kommt mit der Antwort wieder. Sonst schöbe es sich quer über sie nach unten.
            VStack(alignment: .leading, spacing: 16) {
                if !open.isEmpty {
                    SuggestedQuestions(questions: open) { topic in
                        SuggestionPill(text: session.text(of: topic, at: ply)) { ask(topic) }
                            .matchedGeometryEffect(id: Match(topic: topic, round: asked.count), in: questions, properties: .position, anchor: .trailing)
                    }
                }
                if let stand { ContinueButton(session: session, stand: stand).onUserSide() }
            }
            .id(asked.count)
            .transition(.asymmetric(insertion: .answer, removal: .identity))
        }
        // Bis zum Ende des Gesprächs: Mit der Antwort sind auch die nächsten Fragen zu sehen.
        .backgroundPreferenceValue(NewestQuestion.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .drawerText) } action: { answerFrame = $0 }
                        .padding(.top, max(0, proxy[anchor].minY))
                }
            }
            .transaction { $0.animation = nil }
        }
        .animation(reduceMotion ? nil : .page, value: session.answers)
    }

    @ViewBuilder private func answer(to topic: ReviewQuestion) -> some View {
        switch topic {
        case .coach(let question): if let answer = session.answer(to: question, at: ply) { reply(answer) }
        case .reply: CoachBubble { CoachParagraphs(session.reply(at: ply)?.text ?? "") }
        case .better, .flaw: VStack(alignment: .leading, spacing: 16) { ownAnswer(topic) }
        }
    }

    @ViewBuilder private func reply(_ answer: ReviewSession.Answer) -> some View {
        let isTyping = answer.message == nil && answer.error == nil
        VStack(alignment: .leading, spacing: 16) {
            CoachBubble(mood: isTyping ? .thinking : .calm, isTyping: isTyping) {
                if isTyping {
                    TypingIndicator().transition(.sentence)
                } else {
                    Group {
                        if let message = answer.message {
                            CoachParagraphs(message.text)
                        } else if let error = answer.error {
                            Text(error.text).foregroundStyle(Color.inkMuted)
                        }
                    }
                    // Der Text kommt erst, wenn die Blase für ihn breit genug ist.
                    .transition(.asymmetric(insertion: .answer, removal: .identity))
                }
            }
            if answer.error?.canRetry == true {
                Button("Noch einmal") { ask(.coach(answer.question)) }.buttonStyle(.compact).onUserSide()
            }
        }
    }

    private func ask(_ topic: ReviewQuestion) {
        withAnimation(reduceMotion ? nil : .page) {
            newest = AskedQuestion(ply: ply, topic: topic)
            answerFrame = nil
            onAsk(topic)
            if case .coach(let question) = topic { session.ask(question, at: ply) }
        }
    }
}

extension AnyTransition {
    /// Antwort unter einer angetippten Frage. Erst wenn die Fragen darunter Platz gemacht haben, sonst liegen beide übereinander.
    static var answer: AnyTransition { .opacity.animation(.easeOut(duration: 0.2).delay(0.25)) }

    /// Ein Satz löst an derselben Stelle einen anderen ab. Der alte weicht sofort, sonst wären kurz beide unleserlich übereinander.
    static var sentence: AnyTransition { .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .identity) }
}

/// Lage der zuletzt angetippten Frage.
private struct NewestQuestion: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Läuft, sobald der jetzige Durchlauf samt Layout steht. Nur aus `onChange` und Verwandten:
/// Die gehören zu dem Durchlauf, ein Knopf kommt noch davor.
@MainActor func afterLayout(_ action: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async { action() }
}

extension ReviewTour {
    /// „2 von 5“
    var highlightProgress: String? { highlightNumber.map { "\($0) von \(highlights.count)" } }
}
