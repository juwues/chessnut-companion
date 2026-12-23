import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

// Bausteine, die sich vollständige und geführte Analyse teilen.

/// Kleines Brett, das stehen bleibt, darunter der rollende Inhalt.
struct ReviewStage<Board: View, Content: View>: View {
    @ViewBuilder var board: Board
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift bliebe unter einem festen Brett kein Platz zum Lesen.
        let isPinned = !typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            if isPinned { framedBoard.padding(.bottom, 12) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !isPinned { framedBoard }
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var framedBoard: some View {
        board
            .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.7, 360) }
            .frame(maxWidth: .infinity)
    }
}

/// Stellung nach dem gezeigten Zug oder nach dem besseren.
struct ReviewBoard: View {
    var session: ReviewSession
    var moment: CoachMoment?
    var showsBetter: Bool

    var body: some View {
        if showsBetter, let move = session.shownMove?.bestMove, let better = session.positionAfterBetterMove {
            BoardView(placement: better, bottom: session.record.playerSide, lastMove: move,
                      annotation: BoardAnnotation(arrows: [.init(from: move.from, to: move.to, tone: .good)]))
        } else {
            BoardView(placement: Placement(fen: session.game.fen(atPly: session.ply)) ?? .start, bottom: session.record.playerSide,
                      lastMove: session.ply > 0 ? session.game.moves[session.ply - 1].move : nil, annotation: annotation)
        }
    }

    private var annotation: BoardAnnotation {
        if let answer = session.answers.last, answer.ply == session.ply, let message = answer.message { return message.annotation }
        return moment?.message.annotation ?? .none
    }
}

extension ReviewSession {
    /// Nichts, was schon als Überschrift über dem Zug steht.
    func bubbleTitle(_ moment: CoachMoment?) -> String? {
        guard let title = moment?.title, !title.isEmpty, title != shownHighlight?.kind.title else { return nil }
        return title
    }
}

/// Wer hat was gezogen, und wie gut war das.
struct MoveHeading: View {
    var session: ReviewSession
    var move: ReviewedMove
    var showsBetter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            if showsBetter, let better = session.betterMove {
                MoveLabel(better, detail: detail)
            } else {
                MoveLabel(MoveWording(session.game.moves[move.ply]), detail: detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detail: String { "Zug \(session.game.moves[move.ply].number)" }
    private var isPlayer: Bool { move.side == session.record.playerSide }

    private var caption: String {
        if showsBetter { return "Das wäre besser gewesen" }
        if let highlight = session.shownHighlight { return highlight.kind.title }
        return "\(isPlayer ? "Du" : session.record.opponent.displayName): \(move.judgement.title)"
    }

    private var color: Color {
        if showsBetter { return .good }
        return session.shownHighlight?.kind.color ?? move.judgement.color ?? .inkMuted
    }
}

/// Untere Leiste beider Analysen: weiter, zurück und der Schalter für die Schrittweite.
struct TourControls: View {
    @Bindable var session: ReviewSession
    /// Hauptknopf am Ende des Wegs.
    var finishTitle: String
    var finish: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let tour = session.tour
        VStack(spacing: 8) {
            HStack {
                Text(progress).font(.subheadline).foregroundStyle(Color.inkMuted).monospacedDigit()
                Spacer()
                Toggle("Nur Highlights", isOn: $session.tour.highlightsOnly).font(.subheadline).fixedSize()
            }
            .frame(minHeight: 44)
            HStack(spacing: 8) {
                Button("Zurück") { session.tour.goBack() }
                    .buttonStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .containerRelativeFrame(.horizontal) { width, _ in width * 0.3 }
                    .disabled(tour.previous == nil)
                if tour.next == nil {
                    Button(finishTitle, action: finish).buttonStyle(.primary)
                } else {
                    Button(nextTitle) { session.tour.advance() }.buttonStyle(.primary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.ground)
        .overlay(alignment: .top) { Divider().overlay(Color.hairline) }
        .onChange(of: tour.highlightsOnly) { _, value in model.settings.highlightsOnly = value }
        .sensoryFeedback(.selection, trigger: tour.stop)
    }

    private var nextTitle: String {
        if session.tour.next == .end { return "Zum Abschluss" }
        return session.tour.highlightsOnly ? "Nächstes Highlight" : "Nächster Schritt"
    }

    private var progress: String {
        let tour = session.tour
        if tour.highlightsOnly {
            return tour.highlightNumber.map { "\($0) von \(tour.highlights.count)" } ?? ""
        }
        guard case .move(let index) = tour.stop else { return "" }
        return "Zug \(session.game.moves[index].number)"
    }
}

/// Rückfragen zur gezeigten Stellung, nur mit Claude.
struct QuestionSection: View {
    var session: ReviewSession
    @State private var question = ""
    @FocusState private var isAsking: Bool

    var body: some View {
        if session.canAsk {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(session.answers.filter { $0.ply == session.ply }) { answer in
                    Text(answer.question).fontWeight(.medium)
                    CoachBubble(mood: answer.message == nil && answer.error == nil ? .thinking : .calm) {
                        if let message = answer.message {
                            Text(message.text).fixedSize(horizontal: false, vertical: true)
                        } else if let error = answer.error {
                            Text(error.text).foregroundStyle(Color.inkMuted)
                        } else {
                            ProgressView().controlSize(.small).accessibilityLabel("Coach denkt nach")
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Frag den Coach", text: $question, axis: .vertical)
                        .focused($isAsking)
                        .lineLimit(1...4)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .outlined()
                    Button(action: ask) {
                        Image(systemName: "arrow.up").font(.body.weight(.bold)).foregroundStyle(Color.ground)
                            .frame(width: 44, height: 44).background(Color.ink, in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(PressStyle())
                    .opacity(canSend ? 1 : 0.4)
                    .disabled(!canSend)
                    .accessibilityLabel("Frage senden")
                }
            }
        }
    }

    private var canSend: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !session.isAnswering }

    private func ask() {
        session.ask(question.trimmingCharacters(in: .whitespacesAndNewlines))
        question = ""
        isAsking = false
    }
}
