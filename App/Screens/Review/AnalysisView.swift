import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Klassische Analyse: Verlauf, Einstufungen und Zugtabelle. Der Coach lässt sich dazuholen.
struct AnalysisView: View {
    var session: ReviewSession
    @Environment(AppModel.self) private var model
    @State private var hasCoach = false
    @State private var newest: AskedQuestion?
    /// Lage der neuesten Frage samt Antwort auf der Karte.
    @State private var answerFrame: CGRect?
    /// Zählt nur die Knöpfe mit: Wer in der Zugtabelle tippt, soll seine Stelle dort behalten.
    @State private var page = 0
    /// Der Zug wurde zuletzt in Verlauf oder Zugtabelle gewählt. Dann bleiben beide stehen, auch wenn der Text darüber wechselt.
    @State private var isBrowsing = false
    @State private var movesTop: CGFloat = 0
    @State private var hasStarted = false

    private var side: Side { session.side }
    private var graphTitle: String { session.record.isTwoPlayer ? "Gewinnchance für \(session.record.name(of: side))" : "Deine Gewinnchance" }

    var body: some View {
        let moment = hasCoach ? session.shownMoment : nil
        let scene = session.scene(ply: session.ply, moment: moment)
        BoardDrawer(focus: scene.focus, rows: BoardWindow.rows(for: scene.focus), bottom: side, page: AnyHashable(page), answer: answerFrame, steady: isBrowsing ? movesTop : nil) {
            ReviewBoard(session: session, scene: scene)
        } content: {
            shownMove
            coach
            ContinueButton(session: session, stand: scene.stand)
            if let review = session.record.review {
                VStack(alignment: .leading, spacing: 8) {
                    Text(graphTitle).font(.headline)
                    WinGraph(review: review, title: graphTitle, player: side, ply: session.ply, select: browse).frame(height: 96)
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .drawerText).minY } action: { movesTop = $0 }
                MoveTable(review: review, game: session.game, ply: session.ply, select: browse)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            TourControls(session: session, offersEveryMove: true, finishTitle: "Von vorn", finish: { session.tour.restart() }, onStep: { page += 1; isBrowsing = false })
        }
        .screen()
        .navigationTitle("Analyse")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Wer aus einer hier begonnenen Partie zurückkommt, ist noch an derselben Stelle.
            guard !hasStarted else { return }
            hasStarted = true
            // Beide Wege teilen sich den Rundgang, jeder beginnt vorn.
            session.tour.restart()
            session.tour.highlightsOnly = model.settings.highlightsOnly
            if session.record.report != nil { hasCoach = true }
        }
        .onChange(of: session.ply) {
            newest = nil
            answerFrame = nil
        }
    }

    private func browse(to ply: Int) {
        isBrowsing = true
        session.tour.show(ply: ply)
    }

    @ViewBuilder private var shownMove: some View {
        if let move = session.shownMove {
            VStack(alignment: .leading, spacing: 8) {
                MoveHeading(session: session, move: move, highlight: session.shownHighlight)
                // Ist der Coach da, sagt er es selbst.
                if !hasCoach, let advice = betterAdvice(for: move) { CoachParagraphs(advice) }
                if let text = detail(move) {
                    Text(text).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Text(session.record.continuedFrom == nil ? "Grundstellung" : "Ausgangsstellung").font(.body.weight(.semibold))
        }
    }

    private func betterAdvice(for move: ReviewedMove) -> String? { move.judgement.color == nil ? nil : session.betterAdvice }

    private func detail(_ move: ReviewedMove) -> String? {
        var parts: [String] = []
        if move.judgement.color != nil {
            // Findet sich kein anderer Grund, nennt schon die Begründung die Gewinnchance.
            if session.betterAdvice?.contains("Gewinnchance") != true {
                let whose = session.record.isTwoPlayer ? "Die Gewinnchance von \(session.record.name(of: move.side))"
                    : move.side == side ? "Deine Gewinnchance" : "Die Gewinnchance deines Gegners"
                parts.append("\(whose) fiel von \(Int(move.winBefore.rounded())) auf \(Int(move.winAfter.rounded())) %.")
            }
        }
        if let likelihood = move.humanLikelihood, move.side == side {
            let percent = Int((likelihood * 100).rounded()), elo = session.record.referenceElo
            parts.append(percent < 1 ? "Kaum jemand mit Elo \(elo) zieht so." : "So ziehen etwa \(percent) % der Spieler mit Elo \(elo).")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    @ViewBuilder private var coach: some View {
        if !hasCoach {
            Button {
                isBrowsing = false
                withAnimation(.page) { hasCoach = true }
                session.requestReport()
            } label: {
                HStack(spacing: 8) {
                    CoachFigure(size: 32)
                    Text("Coach dazuholen")
                }
            }
            .buttonStyle(.secondary)
        } else {
            if let moment = session.shownMoment {
                CoachBubble(mood: session.shownHighlight?.kind.mood ?? .calm, title: session.bubbleTitle(moment, highlight: session.shownHighlight)) {
                    CoachParagraphs(moment.message.text)
                    if let move = session.shownMove, let advice = betterAdvice(for: move) { CoachParagraphs(advice) }
                }
            } else {
                CoachBubble { CoachParagraphs(session.summary ?? "") }
            }
            switch session.reportState {
            case .loading:
                Label { Text("Die Erklärungen werden noch ausführlicher.") } icon: { ProgressView().controlSize(.small) }
                    .font(.subheadline).foregroundStyle(Color.inkMuted)
            case .failed(let error):
                HStack {
                    Text(error.text).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Noch einmal") { session.requestReport() }.buttonStyle(.compact)
                }
            case .idle, .done: EmptyView()
            }
            QuestionSection(session: session, ply: session.ply, newest: $newest, answerFrame: $answerFrame) { isBrowsing = false }
        }
    }
}

/// Alle Züge mit Einstufung. Nur hier stehen Kürzel im Vordergrund.
private struct MoveTable: View {
    var review: GameReview
    var game: ChessGame
    var ply: Int
    var select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Alle Züge").font(.headline)
            Grid(horizontalSpacing: 4, verticalSpacing: 0) {
                ForEach(rows, id: \.number) { row in
                    GridRow {
                        Text("\(row.number).").foregroundStyle(Color.inkMuted).gridColumnAlignment(.trailing)
                        cell(row.white)
                        cell(row.black)
                    }
                }
            }
            .monospacedDigit()
        }
    }

    private var rows: [(number: Int, white: ReviewedMove?, black: ReviewedMove?)] {
        Dictionary(grouping: review.moves) { game.moves[$0.ply].number }
            .map { number, pair in (number, pair.first { $0.side == .white }, pair.first { $0.side == .black }) }
            .sorted { $0.number < $1.number }
    }

    @ViewBuilder private func cell(_ move: ReviewedMove?) -> some View {
        if let move {
            let wording = MoveWording(game.moves[move.ply])
            let isShown = ply == move.ply + 1
            Button { select(move.ply + 1) } label: {
                HStack(spacing: 6) {
                    PieceTile(piece: wording.piece, size: 26)
                    Text(wording.notation).foregroundStyle(Color.ink)
                    Text(move.judgement.glyph).fontWeight(.semibold).foregroundStyle(move.judgement.color ?? .clear)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isShown ? Color.action.opacity(0.14) : .clear, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay { if isShown { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.action, lineWidth: 1.5) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            // Sonst gleitet die angetippte Zelle mit dem Druckeffekt an ihre neue Stelle, während die übrigen schon dort stehen.
            .geometryGroup()
            .accessibilityLabel("\(wording.text), \(move.judgement.title)")
            .accessibilityAddTraits(isShown ? .isSelected : [])
        } else {
            Color.clear.frame(height: 44)
        }
    }
}

/// Gewinnchance des Nutzers über die Partie. Ziehen wählt einen Zug.
private struct WinGraph: View {
    var review: GameReview
    var title: String
    var player: Side
    var ply: Int
    var select: (Int) -> Void

    var body: some View {
        let values = review.winChances(for: player)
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
            .gesture(DragGesture(minimumDistance: 4).onChanged { pick($0.location.x, size) })
            .onTapGesture { pick($0.x, size) }
        }
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .panel()
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(values.indices.contains(ply) ? "\(Int(values[ply].rounded())) Prozent" : "")
        .accessibilityAdjustableAction { select(ply + ($0 == .increment ? 1 : -1)) }
    }

    private func x(_ ply: Int, _ size: CGSize) -> CGFloat { size.width * CGFloat(ply) / CGFloat(max(review.moves.count, 1)) }

    private func pick(_ x: CGFloat, _ size: CGSize) { select(Int((x / size.width * CGFloat(review.moves.count)).rounded())) }
}
