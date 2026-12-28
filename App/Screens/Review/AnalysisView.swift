import Analysis
import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Vollständige Analyse: zum Nachschlagen und Ausprobieren. Brett und Verlauf stehen fest, darunter rollt, was dazu zu wissen ist.
/// Hier spricht niemand. Erklärt wird in `GuidedReviewView`.
struct AnalysisView: View {
    var session: ReviewSession
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var explorer: MoveExplorer
    @State private var position = ScrollPosition(edge: .top)
    /// Der Zug wurde zuletzt in der Zugtabelle gewählt. Dann bleibt sie stehen, auch wenn der Inhalt darüber höher oder niedriger wird.
    @State private var isBrowsing = false
    @State private var offset: CGFloat = 0
    @State private var hasStarted = false

    init(session: ReviewSession) {
        self.session = session
        _explorer = State(initialValue: MoveExplorer(session: session))
    }

    var body: some View {
        GeometryReader { proxy in
            // Auch auf dem kleinsten iPhone bleibt darunter Platz für die Züge zur Wahl.
            let share = typeSize.isAccessibilitySize ? 0.34 : 0.46
            let side = max(0, min(proxy.size.width - 32, proxy.size.height * share, 460) - 2 * BoardFrame.rim)
            VStack(spacing: 0) {
                board.frame(width: side, height: side).boardFrame()
                if let review = session.record.review {
                    WinGraph(review: review, highlights: session.highlights, player: session.side, name: viewpoint,
                             ply: session.ply, chance: explorer.winChance, score: explorer.score, isOver: explorer.position.isOver, select: browse)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                details
            }
            .frame(maxWidth: .infinity)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { controls }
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
        }
        .onChange(of: session.tour.highlightsOnly) { _, value in model.settings.highlightsOnly = value }
        .task(id: explorer.path) { await explorer.look() }
    }

    /// Zu zweit spricht niemand mit „du“.
    private var viewpoint: String? { session.record.isTwoPlayer ? session.record.name(of: session.side) : nil }

    private var board: some View {
        let place = explorer.place
        return ReviewBoard(session: session, scene: BoardScene(stand: .init(ply: place.ply, showing: place.showing)),
                           legalMoves: { explorer.position.legalMoves(from: $0) }, onMove: { move in explore { $0.play(move) } })
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    shownMove
                    if !explorer.candidates.isEmpty {
                        CandidateTable(candidates: explorer.candidates, elo: session.record.referenceElo, name: viewpoint) { candidate in explore { $0.show(candidate) } }
                    }
                    if !explorer.line.moves.isEmpty {
                        LineStrip(line: explorer.line) { index in explore { $0.follow(to: index) } }
                    }
                    ContinueButton(session: session, stand: .init(ply: explorer.place.ply, showing: explorer.place.showing))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { old, new in
                    // Ohne Fahrt, sonst sähe man den Sprung, den sie ausgleicht.
                    if isBrowsing, offset > 0 { position.scrollTo(y: max(0, offset + new - old)) }
                }
                if let review = session.record.review {
                    MoveTable(session: session, review: review, ply: explorer.isOffGame ? nil : session.ply) { browse(to: $0, inTable: true) }
                    JudgementTable(session: session, review: review)
                }
            }
            .padding(16)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
        // Der Text läuft unter dem Verlauf aus, statt abgeschnitten zu wirken.
        .overlay(alignment: .top) {
            LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 16).allowsHitTesting(false)
        }
    }

    @ViewBuilder private var shownMove: some View {
        if explorer.isOffGame {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ausprobiert").font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkMuted)
                if let move = explorer.position.lastMove { MoveLabel(MoveWording(move), detail: "Zug \(move.number)") }
                if let chance = explorer.winChance, let played = explorer.playedWinChance { note("\(whose(session.side)) läge bei \(percent(chance)) statt \(percent(played)) %.") }
            }
        } else if let move = session.shownMove {
            VStack(alignment: .leading, spacing: 8) {
                MoveHeading(session: session, move: move)
                if move.judgement.color != nil { note("\(whose(move.side)) fiel von \(percent(move.winBefore)) auf \(percent(move.winAfter)) %.") }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(session.record.continuedFrom == nil ? "Grundstellung" : "Ausgangsstellung").font(.body.weight(.semibold))
                note("Zieh auf dem Brett, um eigene Züge auszuprobieren.")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    private func whose(_ side: Side) -> String {
        session.record.isTwoPlayer ? "Die Gewinnchance von \(session.record.name(of: side))" : side == session.side ? "Deine Gewinnchance" : "Die Gewinnchance deines Gegners"
    }

    private func percent(_ value: Double) -> String { "\(Int(value.rounded()))" }

    @ViewBuilder private var controls: some View {
        if explorer.isOffGame {
            StepBar(back: { explorer.goBack() }) {
                Button("Zur Partie") { explorer.returnToGame() }.buttonStyle(.primary)
            }
            .sensoryFeedback(.selection, trigger: explorer.path)
        } else {
            TourControls(session: session, finishTitle: "Von vorn", finish: { session.tour.restart() }, onStep: toTop)
        }
    }

    // MARK: - Bewegen

    /// Neben der Partie. Danach soll der Zug zu sehen sein, um den es geht.
    private func explore(_ step: (MoveExplorer) -> Void) {
        step(explorer)
        toTop()
    }

    private func toTop() {
        isBrowsing = false
        if offset > 0 { withAnimation(.page) { position.scrollTo(edge: .top) } }
    }

    private func browse(to ply: Int) { browse(to: ply, inTable: isBrowsing) }

    private func browse(to ply: Int, inTable: Bool) {
        isBrowsing = inTable
        explorer.returnToGame()
        session.tour.show(ply: ply)
    }
}

/// Was an dieser Stelle möglich war: Stockfish bewertet, Maia schätzt, wie oft Menschen so ziehen. Antippen zeigt den Zug auf dem Brett.
private struct CandidateTable: View {
    var candidates: [MoveExplorer.Candidate]
    var elo: Int
    /// Zu zweit steht hier, aus wessen Sicht bewertet wird.
    var name: String?
    var select: (MoveExplorer.Candidate) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            VStack(spacing: 0) {
                ForEach(candidates) { row($0) }
            }
            // Zeilen und Hintergrund sollen über den Rand ragen, nicht der Text.
            .padding(.horizontal, -8)
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var explanation: String {
        let hasMate = candidates.contains { if case .mate = $0.score { true } else { false } }
        return "Bewertung von Stockfish in Bauern, Plus ist gut für \(name ?? "dich").\(hasMate ? " M steht für Matt in so vielen Zügen." : "") Die Prozente schätzt Maia: So oft ziehen Spieler mit Elo \(elo) so."
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Züge zur Wahl").font(.headline)
            Spacer(minLength: 8)
            if !typeSize.isAccessibilitySize {
                Group {
                    Text("Bewertung").frame(width: 80, alignment: .trailing)
                    Text("Elo \(String(elo))").frame(width: 72, alignment: .trailing)
                }
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ candidate: MoveExplorer.Candidate) -> some View {
        let score = candidate.score?.text ?? "…"
        let share = candidate.likelihood.map { $0 < 0.01 ? "< 1 %" : "\(Int(($0 * 100).rounded())) %" } ?? "…"
        return Button { select(candidate) } label: {
            HStack(spacing: 8) {
                PieceTile(piece: candidate.wording.piece, size: 26)
                Text(candidate.wording.notation).fontWeight(candidate.isShown ? .semibold : .regular)
                if candidate.isPlayed { Text("gespielt").font(.footnote).foregroundStyle(Color.inkMuted) }
                Spacer(minLength: 0)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .trailing) { Text(score); Text(share).foregroundStyle(Color.inkMuted) }
                } else {
                    Text(score).frame(width: 64, alignment: .trailing)
                    Text(share).foregroundStyle(Color.inkMuted).frame(width: 64, alignment: .trailing)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .monospacedDigit()
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .marked(candidate.isShown)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(spoken(candidate, share: share))
        .accessibilityAddTraits(candidate.isShown ? .isSelected : [])
    }

    private func spoken(_ candidate: MoveExplorer.Candidate, share: String) -> String {
        var parts = [candidate.wording.text]
        if candidate.isPlayed { parts.append("gespielt") }
        if let score = candidate.score { parts.append("Bewertung \(score.spokenText(for: name ?? "dich"))") }
        if candidate.likelihood != nil { parts.append("ziehen \(share.replacing("<", with: "unter")) der Spieler") }
        return parts.joined(separator: ", ")
    }
}

/// Zugfolge zum Antippen: wie es weitergehen könnte oder, neben der Partie, wo man darin steht.
private struct LineStrip: View {
    var line: MoveExplorer.Line
    var select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("So könnte es weitergehen").font(.headline)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Array(line.moves.enumerated()), id: \.offset) { index, move in
                        if index == 0 || move.side == .white {
                            Text(move.side == .white ? "\(move.number)." : "\(move.number)…").foregroundStyle(Color.inkMuted).accessibilityHidden(true)
                        }
                        let isShown = index == line.current
                        Button { select(index) } label: {
                            Text(GermanNotation.display(move.san))
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.action)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 44, minHeight: 44)
                                .marked(isShown)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(MoveWording(move).text)
                        .accessibilityAddTraits(isShown ? .isSelected : [])
                    }
                }
                .monospacedDigit()
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            // Läuft bis zum Bildschirmrand, damit man sieht, dass es weitergeht.
            .padding(.horizontal, -16)
        }
    }
}

/// Alle Züge mit Einstufung, auf Wunsch nur die Highlights. Der Schalter gilt auch für die Knöpfe darunter.
private struct MoveTable: View {
    @Bindable var session: ReviewSession
    var review: GameReview
    /// Gezeigte Stellung, `nil` neben der Partie.
    var ply: Int?
    var select: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(); toggle }
                VStack(alignment: .leading, spacing: 8) { title; toggle }
            }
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

    private var title: some View { Text("Alle Züge").font(.headline) }
    private var toggle: some View { Toggle("Nur Highlights", isOn: $session.tour.highlightsOnly).font(.subheadline).fixedSize() }

    private var rows: [(number: Int, white: ReviewedMove?, black: ReviewedMove?)] {
        let moves = session.tour.highlightsOnly ? review.moves.filter { session.tour.highlights.contains($0.ply) } : review.moves
        return Dictionary(grouping: moves) { session.game.moves[$0.ply].number }
            .map { number, pair in (number, pair.first { $0.side == .white }, pair.first { $0.side == .black }) }
            .sorted { $0.number < $1.number }
    }

    @ViewBuilder private func cell(_ move: ReviewedMove?) -> some View {
        if let move {
            let wording = MoveWording(session.game.moves[move.ply])
            let isShown = ply == move.ply + 1
            Button { select(move.ply + 1) } label: {
                HStack(spacing: 6) {
                    // Bei sehr großer Schrift zählt die Breite für das Kürzel.
                    if !typeSize.isAccessibilitySize { PieceTile(piece: wording.piece, size: 26) }
                    Text(wording.notation).foregroundStyle(Color.ink)
                    Text(move.judgement.glyph).fontWeight(.semibold).foregroundStyle(move.judgement.color ?? .clear)
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .marked(isShown)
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

/// Wie oft jede Einstufung vorkam, beide Seiten nebeneinander.
private struct JudgementTable: View {
    var session: ReviewSession
    var review: GameReview
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Bei sehr großer Schrift bräche die Überschrift neben den Namen mitten im Wort um.
        let isLarge = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 8) {
            if isLarge { Text("Einstufungen").font(.headline) }
            table(isTitled: !isLarge)
        }
    }

    private func table(isTitled: Bool) -> some View {
        // Zu zweit bleibt Weiß links, wie in der Übersicht.
        let first = session.record.isTwoPlayer ? Side.white : session.side
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
            GridRow {
                Text(isTitled ? "Einstufungen" : "").font(.headline)
                Text(session.record.name(of: first)).gridColumnAlignment(.trailing)
                Text(session.record.name(of: first.opposite)).gridColumnAlignment(.trailing)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.bottom, 8)
            ForEach(MoveJudgement.allCases, id: \.self) { judgement in
                let own = review.count(judgement, for: first), other = review.count(judgement, for: first.opposite)
                Divider().overlay(Color.hairline)
                GridRow {
                    HStack(spacing: 6) {
                        Text(judgement.title)
                        Text(judgement.glyph).fontWeight(.semibold).foregroundStyle(judgement.color ?? .clear)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .accessibilityElement()
                    .accessibilityLabel("\(judgement.title): \(session.record.name(of: first)) \(own), \(session.record.name(of: first.opposite)) \(other)")
                    Text("\(own)").accessibilityHidden(true)
                    Text("\(other)").accessibilityHidden(true)
                }
                .monospacedDigit()
            }
        }
    }
}

private extension View {
    /// Der Zug, der gerade auf dem Brett zu sehen ist.
    func marked(_ isShown: Bool) -> some View {
        background(isShown ? Color.action.opacity(0.14) : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay { if isShown { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.action, lineWidth: 1.5) } }
            .contentShape(Rectangle())
    }
}

/// Gewinnchance des Nutzers über die Partie, darüber ihr Wert und die Bewertung der gezeigten Stellung. Ziehen wählt einen Zug.
private struct WinGraph: View {
    var review: GameReview
    var highlights: [Highlight]
    var player: Side
    /// Zu zweit steht hier, um wen es geht.
    var name: String?
    var ply: Int
    /// Kann neben der Partie liegen, dann weicht der Wert vom Verlauf ab. `nil`, solange gerechnet wird.
    var chance: Double?
    var score: Score?
    var isOver: Bool
    var select: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String { name.map { "Gewinnchance für \($0)" } ?? "Deine Gewinnchance" }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(Color.inkMuted)
                Text(chance.map { "\(Int($0.rounded())) %" } ?? "…").fontWeight(.semibold)
                Spacer(minLength: 8)
                // Bei sehr großer Schrift reicht die Zeile nur für einen Wert. Der andere steht auch unter „Züge zur Wahl“.
                if !isOver, !typeSize.isAccessibilitySize {
                    Text("Stockfish").foregroundStyle(Color.inkMuted)
                    Text(score?.text ?? "…").fontWeight(.semibold)
                }
            }
            .font(.footnote)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityElement()
            .accessibilityLabel([chance.map { "\(title): \(Int($0.rounded())) Prozent" }, isOver ? nil : score.map { "Stockfish: \($0.spokenText(for: name ?? "dich"))" }].compactMap(\.self).joined(separator: ", "))
            graph.frame(height: 52)
        }
    }

    private var graph: some View {
        let values = review.winChances(for: player)
        return GeometryReader { proxy in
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
                var cursor = Path()
                cursor.addLines([CGPoint(x: x(ply, size), y: 0), CGPoint(x: x(ply, size), y: size.height)])
                context.stroke(cursor, with: .color(.ink), lineWidth: 1)
                for (index, color) in marks {
                    // Am Rand bleibt der Punkt ganz zu sehen.
                    let point = CGPoint(x: min(max(points[index + 1].x, 4), size.width - 4), y: min(max(points[index + 1].y, 4), size.height - 4))
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)), with: .color(color))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { pick($0.location.x, size) })
            .onTapGesture { pick($0.x, size) }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .panel(12)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(values.indices.contains(ply) ? "\(Int(values[ply].rounded())) Prozent" : "")
        .accessibilityAdjustableAction { select(ply + ($0 == .increment ? 1 : -1)) }
    }

    /// Stellen, die sich lohnen: die Highlights und jeder weitere Fehler des Nutzers.
    private var marks: [(Int, Color)] {
        let kinds = Dictionary(highlights.map { ($0.ply, $0.kind.color) }) { first, _ in first }
        return review.moves.compactMap { move in
            // Ein Fehler hat dieselbe Farbe wie sein Zeichen in der Tabelle.
            if let color = kinds[move.ply] { return (move.ply, move.judgement.color ?? color) }
            return move.side == player && [.mistake, .blunder].contains(move.judgement) ? (move.ply, move.judgement.color ?? .ink) : nil
        }
    }

    private func x(_ ply: Int, _ size: CGSize) -> CGFloat { size.width * CGFloat(ply) / CGFloat(max(review.moves.count, 1)) }

    private func pick(_ x: CGFloat, _ size: CGSize) { select(Int((x / size.width * CGFloat(review.moves.count)).rounded())) }
}
