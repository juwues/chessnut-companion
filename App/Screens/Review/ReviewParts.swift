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
    /// Gezeigte Stellung, `nil`, solange die Karte das Brett ganz verdeckt.
    var ply: Int?
    var moment: CoachMoment?
    var showsBetter: Bool

    private struct Shown: Hashable { var ply: Int; var isBetter: Bool }

    @State private var shown: Shown?
    @State private var wasCovered = false
    /// Pfeile erscheinen erst, wenn der Zug steht.
    @State private var isSettled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var target: Shown? { ply.map { Shown(ply: $0, isBetter: showsBetter) } }

    var body: some View {
        let now = shown ?? target ?? Shown(ply: 0, isBetter: false)
        // Ein einziges Brett für alle Lagen, sonst glitten die Figuren nicht von einer zur nächsten.
        let better = now.isBetter && now.ply == session.ply ? session.positionAfterBetterMove : nil
        let move = better != nil ? session.shownMove?.bestMove : now.ply > 0 ? session.game.moves[now.ply - 1].move : nil
        BoardView(placement: better ?? Placement(fen: session.game.fen(atPly: now.ply)) ?? .start,
                  bottom: session.record.playerSide, lastMove: move,
                  annotation: !isSettled || now != target ? .none : better == nil ? annotation : arrow(move))
            .task(id: target) { await play(to: target) }
    }

    private func arrow(_ move: ChessMove?) -> BoardAnnotation {
        BoardAnnotation(arrows: move.map { [.init(from: $0.from, to: $0.to, tone: .good)] } ?? [])
    }

    private func play(to target: Shown?) async {
        guard let target else {
            // Die Lage vor dem ersten Zug steht schon bereit, wenn die Karte das Brett freigibt.
            if session.tour.stop == .start, case .move(let first)? = session.tour.next {
                if shown != nil { try? await Task.sleep(for: .milliseconds(400)) }
                guard !Task.isCancelled else { return }
                shown = Shown(ply: first, isBetter: false)
            }
            wasCovered = true
            return
        }
        defer { wasCovered = false }
        guard let from = shown, from != target, !reduceMotion else {
            shown = target
            isSettled = true
            return
        }
        isSettled = false
        let isStep = !wasCovered && !target.isBetter && !from.isBetter && abs(target.ply - from.ply) == 1
        if target.ply > 0, !isStep {
            shown = Shown(ply: target.ply - 1, isBetter: false)
            // Kommt das Brett gerade erst ins Bild, braucht das Auge länger für die Lage davor.
            try? await Task.sleep(for: .milliseconds(wasCovered ? 900 : 600))
            guard !Task.isCancelled else { return }
        }
        shown = target
        try? await Task.sleep(for: .milliseconds(300))
        if !Task.isCancelled { isSettled = true }
    }

    private var annotation: BoardAnnotation {
        if let answer = session.answers.last, answer.ply == session.ply, let message = answer.message { return message.annotation }
        return moment?.message.annotation ?? .none
    }
}

extension ReviewSession {
    /// Felder, die im Blick bleiben, wenn das Brett nur noch als Ausschnitt zu sehen ist: Zielfeld zuerst, dann der Rest.
    func focus(on moment: CoachMoment?, showsBetter: Bool) -> [Square] {
        guard let move = showsBetter ? shownMove?.bestMove : shownMove?.move else { return [] }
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

    private var isPlayer: Bool { move.side == session.record.playerSide }

    private var caption: String {
        if let highlight { return highlight.kind.title }
        return "\(isPlayer ? "Du" : session.record.opponent.displayName): \(move.judgement.title)"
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

/// Rückfragen zur gezeigten Stellung, nur mit Claude.
struct QuestionSection: View {
    var session: ReviewSession
    /// Stellung, zu der die Rückfragen gehören.
    var ply: Int
    /// Solange getippt wird, macht die untere Leiste Platz.
    @Binding var isAsking: Bool
    @State private var question = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if session.canAsk {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(session.answers.filter { $0.ply == ply }) { answer in
                    UserBubble(text: answer.question)
                    CoachBubble(mood: answer.message == nil && answer.error == nil ? .thinking : .calm) {
                        if let message = answer.message {
                            CoachParagraphs(message.text)
                        } else if let error = answer.error {
                            Text(error.text).foregroundStyle(Color.inkMuted)
                        } else {
                            ProgressView().controlSize(.small).accessibilityLabel("Coach denkt nach")
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Frag den Coach", text: $question, prompt: Text("Frag den Coach").foregroundStyle(Color.inkMuted), axis: .vertical)
                        .focused($isFocused)
                        .lineLimit(1...4)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .outlined()
                    Button(action: ask) {
                        Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 44, height: 44).tinted(in: .circle)
                    }
                    .buttonStyle(PressStyle())
                    .opacity(canSend ? 1 : 0.4)
                    .disabled(!canSend)
                    .accessibilityLabel("Frage senden")
                }
            }
            .animation(.page, value: session.answers)
            .onChange(of: isFocused) { isAsking = isFocused }
        }
    }

    private var canSend: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !session.isAnswering }

    private func ask() {
        session.ask(question.trimmingCharacters(in: .whitespacesAndNewlines))
        question = ""
        isFocused = false
    }
}

extension ReviewTour {
    /// „2 von 5“
    var highlightProgress: String? { highlightNumber.map { "\($0) von \(highlights.count)" } }
}
