import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

// Bausteine, die sich vollständige und geführte Analyse teilen.

/// Stellung nach dem gezeigten Zug oder nach dem besseren.
/// Bei einem Sprung steht erst die Lage davor auf dem Brett, dann wird der Zug gespielt: So sieht man ihn, statt ihn zu suchen.
struct ReviewBoard: View {
    var session: ReviewSession
    /// Gezeigte Stellung. Eigens übergeben, damit ein Brett beim Ausblenden nicht schon zur nächsten springt.
    var ply: Int
    var moment: CoachMoment?
    var showsBetter: Bool

    private struct Shown: Hashable { var ply: Int; var isBetter: Bool }

    @State private var shown: Shown?
    /// Pfeile erscheinen erst, wenn der Zug steht.
    @State private var isSettled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var target: Shown { Shown(ply: ply, isBetter: showsBetter) }
    private var before: Shown { Shown(ply: max(0, ply - 1), isBetter: false) }

    var body: some View {
        let now = shown ?? (reduceMotion ? target : before)
        // Ein einziges Brett für alle Lagen, sonst glitten die Figuren nicht von einer zur nächsten.
        let better = now.isBetter ? session.positionAfterBetterMove(at: now.ply) : nil
        let move = better != nil ? session.betterMove(at: now.ply) : now.ply > 0 ? session.game.moves[now.ply - 1].move : nil
        BoardView(placement: better ?? Placement(fen: session.game.fen(atPly: now.ply)) ?? .start,
                  bottom: session.side, lastMove: move,
                  annotation: !isSettled || now != target ? .none : better == nil ? annotation : arrow(move))
            .task(id: target) { await play(to: target) }
    }

    private func arrow(_ move: ChessMove?) -> BoardAnnotation {
        BoardAnnotation(arrows: move.map { [.init(from: $0.from, to: $0.to, tone: .good)] } ?? [])
    }

    private func play(to target: Shown) async {
        guard shown != target, !reduceMotion else {
            shown = target
            isSettled = true
            return
        }
        isSettled = false
        let isStep = shown.map { !target.isBetter && !$0.isBetter && abs(target.ply - $0.ply) == 1 } ?? false
        if target.ply > 0, !isStep {
            // Kommt das Brett gerade erst ins Bild, braucht das Auge länger für die Lage davor.
            let pause = shown == nil ? 900 : 600
            shown = before
            try? await Task.sleep(for: .milliseconds(pause))
            guard !Task.isCancelled else { return }
        }
        shown = target
        try? await Task.sleep(for: .milliseconds(300))
        if !Task.isCancelled { isSettled = true }
    }

    private var annotation: BoardAnnotation {
        // Nicht jede Antwort zeichnet etwas ein, dann bleibt die Zeichnung zum Zug stehen.
        let answer = session.answers.last { $0.ply == ply && $0.message != nil }?.message?.annotation ?? .none
        return answer == .none ? moment?.message.annotation ?? .none : answer
    }
}

extension ReviewSession {
    /// Felder, die im Blick bleiben, wenn die Karte einen Teil des Bretts verdeckt: Zielfeld zuerst, dann der Rest.
    func focus(ply: Int, moment: CoachMoment?, showsBetter: Bool) -> [Square] {
        guard ply > 0, let move = showsBetter ? betterMove(at: ply) : game.moves[ply - 1].move else { return [] }
        let drawing = showsBetter ? .none : moment?.message.annotation ?? .none
        return [move.to, move.from] + drawing.arrows.flatMap { [$0.to, $0.from] } + drawing.marks.map(\.square)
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

    private var caption: String {
        if let highlight { return highlight.kind.title }
        return "\(session.record.name(of: move.side)): \(move.judgement.title)"
    }

    private var color: Color {
        highlight?.kind.color ?? move.judgement.color ?? .inkMuted
    }
}

/// Untere Leiste beider Analysen: weiter und zurück, in der vollständigen dazu der Schalter für die Schrittweite.
struct TourControls: View {
    @Bindable var session: ReviewSession
    /// Der Coach bespricht nur Highlights, dort gibt es nichts umzuschalten.
    var offersEveryMove = false
    /// Hauptknopf am Ende des Wegs.
    var finishTitle: String
    var finish: () -> Void
    /// Nach jedem Tipp auf einen der beiden Knöpfe.
    var onStep: () -> Void = {}
    @Environment(AppModel.self) private var model

    var body: some View {
        let tour = session.tour
        VStack(spacing: 8) {
            if offersEveryMove {
                HStack {
                    Text(progress)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer()
                    Toggle("Nur Highlights", isOn: $session.tour.highlightsOnly).font(.subheadline).fixedSize()
                }
                .frame(minHeight: 44)
            }
            HStack(spacing: 8) {
                Button("Zurück") { session.tour.goBack(); onStep() }
                    .buttonStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .containerRelativeFrame(.horizontal) { width, _ in width * 0.3 }
                    .disabled(tour.previous == nil)
                if tour.next == nil {
                    Button(finishTitle, action: finish).buttonStyle(.primary)
                } else {
                    Button { session.tour.advance(); onStep() } label: {
                        // Zwei überblendete Beschriftungen wären kurz unleserlich.
                        Text(nextTitle).contentTransition(.identity).transaction { $0.animation = nil }
                    }
                    .buttonStyle(.primary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .bottomBar()
        .onChange(of: tour.highlightsOnly) { _, value in if offersEveryMove { model.settings.highlightsOnly = value } }
        .sensoryFeedback(.selection, trigger: tour.stop)
    }

    private var nextTitle: String {
        let tour = session.tour
        if tour.next == .end { return "Zum Abschluss" }
        let isFirst = tour.stop == .start
        return tour.highlightsOnly ? (isFirst ? "Erstes Highlight" : "Nächstes Highlight") : (isFirst ? "Erster Zug" : "Nächster Zug")
    }

    private var progress: String {
        let tour = session.tour
        if tour.highlightsOnly { return tour.highlightProgress ?? "" }
        guard case .move(let index) = tour.stop else { return "" }
        return "Zug \(session.game.moves[index].number)"
    }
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

/// Zuletzt angetippte Frage. Nur ihrer Antwort fährt die Karte nach.
struct AskedQuestion: Equatable {
    var ply: Int
    /// `nil` steht für „Was wäre besser gewesen?“, das die App selbst beantwortet.
    var question: CoachQuestion?
}

/// Feste Fragen zum gezeigten Zug, nur mit verbundener KI. Jede Antwort erscheint unter ihrer Frage, die übrigen bleiben darunter stehen.
struct QuestionSection: View {
    var session: ReviewSession
    /// Stellung, zu der die Fragen gehören.
    var ply: Int
    @Binding var newest: AskedQuestion?
    /// Lage der neuesten Frage samt Antwort auf der Karte.
    @Binding var answerFrame: CGRect?
    var onAsk: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let questions = session.questions(at: ply)
        if !questions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(questions, id: \.self) { question in
                    let answer = session.answer(to: question, at: ply)
                    VStack(alignment: .leading, spacing: 16) {
                        SuggestedQuestion(text: question.text, isAsked: answer != nil) { ask(question) }
                        if let answer {
                            reply(answer).transition(.answer)
                        }
                    }
                    .reportsFrame(to: $answerFrame, when: newest == AskedQuestion(ply: ply, question: question))
                    .padding(.bottom, answer == nil ? 0 : 8)
                }
            }
            .animation(reduceMotion ? nil : .page, value: session.answers)
        }
    }

    @ViewBuilder private func reply(_ answer: ReviewSession.Answer) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            CoachBubble(mood: answer.message == nil && answer.error == nil ? .thinking : .calm) {
                if let message = answer.message {
                    CoachParagraphs(message.text)
                } else if let error = answer.error {
                    Text(error.text).foregroundStyle(Color.inkMuted)
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Coach denkt nach")
                }
            }
            if answer.error?.canRetry == true {
                Button("Noch einmal") { ask(answer.question) }.buttonStyle(.compact).onUserSide()
            }
        }
    }

    private func ask(_ question: CoachQuestion) {
        withAnimation(reduceMotion ? nil : .page) {
            newest = AskedQuestion(ply: ply, question: question)
            answerFrame = nil
            onAsk()
            session.ask(question, at: ply)
        }
    }
}

extension AnyTransition {
    /// Antwort unter einer angetippten Frage. Erst wenn die Fragen darunter Platz gemacht haben, sonst liegen beide übereinander.
    static var answer: AnyTransition { .opacity.animation(.easeOut(duration: 0.2).delay(0.25)) }
}

extension View {
    /// Meldet die Lage auf der Karte. Wer nicht mehr gemeint ist, schweigt, statt die Lage der neueren Antwort zu löschen.
    func reportsFrame(to frame: Binding<CGRect?>, when isNewest: Bool) -> some View {
        onGeometryChange(for: CGRect?.self) { isNewest ? $0.frame(in: .drawerText) : nil } action: { value in
            if let value { frame.wrappedValue = value }
        }
    }
}

extension ReviewTour {
    /// „2 von 5“
    var highlightProgress: String? { highlightNumber.map { "\($0) von \(highlights.count)" } }
}
