import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Hält die Auswertung, solange der Bildschirm offen ist.
struct ReviewContainer: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @State private var session: ReviewSession?

    var body: some View {
        Group {
            if let session { ReviewView(session: session) } else { Color.clear.screen() }
        }
        .onAppear {
            guard session == nil else { return }
            session = model.review(for: id)
            session?.startReview()
        }
        .onDisappear { session?.cancel() }
    }
}

struct ReviewView: View {
    @Bindable var session: ReviewSession
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var showsBest = true
    @FocusState private var isAsking: Bool

    private var side: Side { session.record.playerSide }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 8) {
                        BoardView(placement: placement, bottom: side, lastMove: lastMove, annotation: annotation)
                            .padding(.horizontal, 4)
                        steps.padding(.horizontal, 16)
                    }
                    .id("brett")
                    VStack(alignment: .leading, spacing: 24) {
                        explanation
                        progressOrGraph
                        if session.hasCoach, session.state == .done { coach(scroll) }
                        if session.state == .done { moveList(scroll) }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .screen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let url = session.record.lichessURL ?? model.records.first(where: { $0.id == session.record.id })?.lichessURL {
                    Link("Lichess", destination: url)
                } else if let pgn = try? session.record.pgn(playerName: model.settings.lichessName ?? "Ich") {
                    ShareLink(item: pgn).accessibilityLabel("Partie teilen")
                }
            }
        }
    }

    private var title: String {
        let result = session.record.outcome?.title(for: side) ?? "Partie"
        return "\(result) gegen \(session.record.opponent.displayName)"
    }

    // MARK: - Brett

    private var placement: Placement { Placement(fen: session.game.fen(atPly: session.ply)) ?? .start }
    private var lastMove: ChessMove? { session.ply > 0 ? session.game.moves[session.ply - 1].move : nil }

    private var annotation: BoardAnnotation {
        if let answer = session.answers.last, answer.ply == session.ply, let message = answer.message { return message.annotation }
        guard let shown = session.shownMove, showsBest else { return .none }
        if let moment = session.shownMoment, moment.message.annotation != .none { return moment.message.annotation }
        guard shown.judgement.color != nil, let best = shown.bestMove else { return .none }
        return BoardAnnotation(arrows: [.init(from: best.from, to: best.to, tone: .good)])
    }

    private var steps: some View {
        HStack(spacing: 8) {
            stepButton("Anfang", "backward.end", to: 0)
            stepButton("Zug zurück", "chevron.left", to: session.ply - 1)
            stepButton("Zug vor", "chevron.right", to: session.ply + 1)
            stepButton("Ende", "forward.end", to: session.game.moves.count)
        }
    }

    private func stepButton(_ label: String, _ symbol: String, to ply: Int) -> some View {
        let target = min(max(ply, 0), session.game.moves.count)
        return Button { session.ply = target } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44).panel(8)
                .opacity(target == session.ply ? 0.4 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(target == session.ply)
        .accessibilityLabel(label)
    }

    // MARK: - Erklärung zum gezeigten Zug

    @ViewBuilder private var explanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let move = session.shownMove {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(MoveText.numbered(move, in: session.game)).font(.title3.weight(.semibold))
                    Text(move.judgement.title).font(.subheadline.weight(.medium)).foregroundStyle(move.judgement.color ?? Color.inkMuted)
                }
                if let text = MoveText.detail(move, elo: session.record.opponent.referenceElo, player: side) {
                    Text(text).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                if let moment = session.shownMoment {
                    Text(moment.message.text).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                }
            } else {
                Text(session.ply == 0 ? "Grundstellung" : "Zug \((session.ply + 1) / 2)").font(.title3.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Verlauf

    @ViewBuilder private var progressOrGraph: some View {
        switch session.state {
        case .idle, .running:
            let progress = if case .running(let value) = session.state { value } else { 0.0 }
            VStack(alignment: .leading, spacing: 8) {
                Text("Stockfish prüft jeden Zug").foregroundStyle(Color.inkMuted)
                ProgressView(value: progress)
            }
        case .failed:
            HStack {
                Text("Die Auswertung ist abgebrochen.").foregroundStyle(Color.inkMuted)
                Spacer()
                Button("Noch einmal") { session.startReview() }.buttonStyle(.bordered)
            }
        case .done:
            if let review = session.record.review {
                VStack(alignment: .leading, spacing: 12) {
                    WinGraph(review: review, player: side, ply: $session.ply).frame(height: 96)
                    HStack(alignment: .top) {
                        accuracy("Du", side, review)
                        Spacer()
                        accuracy(session.record.opponent.displayName, side.opposite, review)
                    }
                }
            }
        }
    }

    private func accuracy(_ name: String, _ side: Side, _ review: GameReview) -> some View {
        let value = side == .white ? review.accuracyWhite : review.accuracyBlack
        let mistakes = review.count(.mistake, for: side), blunders = review.count(.blunder, for: side)
        return VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.subheadline).foregroundStyle(Color.inkMuted)
            Text("\(Int(value.rounded())) % genau").font(.headline).monospacedDigit()
            Text("\(mistakes) Fehler, \(blunders) Patzer").font(.subheadline).foregroundStyle(Color.inkMuted).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Coach

    @ViewBuilder private func coach(_ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Coach").font(.headline)
            switch session.reportState {
            case .idle:
                Button { session.requestReport() } label: {
                    Text("Partie besprechen").font(.headline).frame(maxWidth: .infinity, minHeight: 52).panel()
                }
                .buttonStyle(PressStyle())
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Geht die Partie durch, das dauert bis zu einer Minute").foregroundStyle(Color.inkMuted)
                }
            case .failed(let error):
                Text(error.text).foregroundStyle(Color.inkMuted)
                Button("Noch einmal") { session.requestReport() }.buttonStyle(.bordered)
            case .done:
                if let report = session.record.report { reportView(report, scroll) }
            }
            conversation
        }
    }

    private func reportView(_ report: CoachReport, _ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(report.summary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(report.moments) { moment in
                    Button {
                        session.ply = moment.ply + 1
                        withAnimation { scroll.scrollTo("brett", anchor: .top) }
                    } label: {
                        HStack(spacing: 12) {
                            Text(MoveText.numbered(ply: moment.ply, in: session.game)).monospacedDigit().foregroundStyle(Color.inkMuted)
                                .frame(minWidth: 72, alignment: .leading)
                            Text(moment.title).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.inkMuted)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    if moment.id != report.moments.last?.id { Divider().overlay(Color.hairline).padding(.leading, 16) }
                }
            }
            .panel()
            Text("Zum Üben: \(report.training)").foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var conversation: some View {
        ForEach(session.answers) { answer in
            VStack(alignment: .leading, spacing: 6) {
                Text(answer.question).fontWeight(.medium)
                if let message = answer.message {
                    Text(message.text).fixedSize(horizontal: false, vertical: true)
                } else if let error = answer.error {
                    Text(error.text).foregroundStyle(Color.inkMuted)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        HStack(spacing: 8) {
            TextField("Frage zur Stellung", text: $question, axis: .vertical)
                .focused($isAsking)
                .lineLimit(1...4)
                .submitLabel(.send)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .panel()
            Button(action: ask) {
                Image(systemName: "arrow.up").font(.body.weight(.bold)).foregroundStyle(Color.ground)
                    .frame(width: 44, height: 44).background(Color.ink, in: .rect(cornerRadius: 14))
            }
            .buttonStyle(PressStyle())
            .opacity(canAsk ? 1 : 0.35)
            .disabled(!canAsk)
            .accessibilityLabel("Frage senden")
        }
    }

    private var canAsk: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !session.isAnswering }

    private func ask() {
        session.ask(question.trimmingCharacters(in: .whitespacesAndNewlines))
        question = ""
        isAsking = false
    }

    // MARK: - Zugliste

    private func moveList(_ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Züge").font(.headline)
            Grid(horizontalSpacing: 4, verticalSpacing: 0) {
                ForEach(rows, id: \.number) { row in
                    GridRow {
                        Text("\(row.number).").foregroundStyle(Color.inkMuted).gridColumnAlignment(.trailing)
                        cell(row.white, scroll)
                        cell(row.black, scroll)
                    }
                }
            }
            .monospacedDigit()
        }
    }

    private var rows: [(number: Int, white: ReviewedMove?, black: ReviewedMove?)] {
        let moves = session.record.review?.moves ?? []
        return Dictionary(grouping: moves) { session.game.moves[$0.ply].number }
            .map { number, pair in (number, pair.first { $0.side == .white }, pair.first { $0.side == .black }) }
            .sorted { $0.number < $1.number }
    }

    @ViewBuilder private func cell(_ move: ReviewedMove?, _ scroll: ScrollViewProxy) -> some View {
        if let move {
            Button {
                session.ply = move.ply + 1
                withAnimation { scroll.scrollTo("brett", anchor: .top) }
            } label: {
                HStack(spacing: 2) {
                    Text(GermanNotation.display(move.san)).foregroundStyle(Color.ink)
                    Text(move.judgement.glyph).fontWeight(.semibold).foregroundStyle(move.judgement.color ?? .clear)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(session.ply == move.ply + 1 ? Color.surface : .clear, in: .rect(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("\(GermanNotation.display(move.san)), \(move.judgement.title)")
        } else {
            Color.clear.frame(height: 44)
        }
    }
}

/// Gewinnchance des Nutzers über die Partie. Ziehen wählt einen Zug.
struct WinGraph: View {
    var review: GameReview
    var player: Side
    @Binding var ply: Int

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, _ in
                let points = values.enumerated().map { CGPoint(x: x($0, size), y: size.height * (1 - $1 / 100)) }
                var area = Path()
                area.move(to: CGPoint(x: 0, y: size.height))
                points.forEach { area.addLine(to: $0) }
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                context.fill(area, with: .color(.ink.opacity(0.16)))
                var line = Path()
                line.addLines(points)
                context.stroke(line, with: .color(.ink), style: .init(lineWidth: 1.5, lineJoin: .round))
                var middle = Path()
                middle.addLines([CGPoint(x: 0, y: size.height / 2), CGPoint(x: size.width, y: size.height / 2)])
                context.stroke(middle, with: .color(.inkMuted.opacity(0.5)), style: .init(lineWidth: 1, dash: [3, 4]))
                for move in review.moves where move.side == player && (move.judgement == .mistake || move.judgement == .blunder) {
                    let point = points[move.ply + 1]
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)), with: .color(move.judgement.color ?? .ink))
                }
                var cursor = Path()
                cursor.addLines([CGPoint(x: x(ply, size), y: 0), CGPoint(x: x(ply, size), y: size.height)])
                context.stroke(cursor, with: .color(.ink), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { select($0.location.x, size) })
            .onTapGesture { select($0.x, size) }
        }
        .panel(8)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityElement()
        .accessibilityLabel("Deine Gewinnchance")
        .accessibilityValue(values.indices.contains(ply) ? "\(Int(values[ply])) Prozent nach Halbzug \(ply)" : "")
        .accessibilityAdjustableAction { ply = min(max(ply + ($0 == .increment ? 1 : -1), 0), review.moves.count) }
    }

    /// Werte von der Ausgangsstellung bis zum Ende.
    private var values: [Double] {
        guard let first = review.moves.first else { return [50, 50] }
        func own(_ value: Double, _ side: Side) -> Double { side == player ? value : 100 - value }
        return [own(first.winBefore, first.side)] + review.moves.map { own($0.winAfter, $0.side) }
    }

    private func x(_ ply: Int, _ size: CGSize) -> CGFloat { size.width * CGFloat(ply) / CGFloat(max(review.moves.count, 1)) }

    private func select(_ x: CGFloat, _ size: CGSize) {
        ply = min(max(Int((x / size.width * CGFloat(review.moves.count)).rounded()), 0), review.moves.count)
    }
}

enum MoveText {
    static func numbered(ply: Int, in game: ChessGame) -> String {
        let move = game.moves[ply]
        return "\(move.number).\(move.side == .white ? "" : "..") \(GermanNotation.display(move.san))"
    }

    static func numbered(_ move: ReviewedMove, in game: ChessGame) -> String { numbered(ply: move.ply, in: game) }

    static func detail(_ move: ReviewedMove, elo: Int, player: Side) -> String? {
        var parts: [String] = []
        if move.judgement.color != nil, let best = move.bestLine.first {
            let line = move.bestLine.dropFirst().prefix(3).map(GermanNotation.display).joined(separator: " ")
            parts.append("Besser war \(GermanNotation.display(best))\(line.isEmpty ? "" : ", dann \(line)").")
            parts.append("Gewinnchance \(Int(move.winBefore.rounded())) auf \(Int(move.winAfter.rounded())) %.")
        }
        if let likelihood = move.humanLikelihood, move.side == player {
            let percent = Int((likelihood * 100).rounded())
            parts.append(percent < 1 ? "Kaum jemand um \(elo) zieht so." : "So ziehen etwa \(percent) % der Spieler um \(elo).")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
