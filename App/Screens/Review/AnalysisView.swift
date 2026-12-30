import Analysis
import ChessDomain
import EngineKit
import PlaySession
import SwiftUI
import UIKit

/// Vollständige Analyse: zum Nachschlagen und Ausprobieren. Die ganze Seite rollt, das Brett wird dabei kleiner und bleibt oben stehen.
/// Hier spricht niemand. Erklärt wird in `GuidedReviewView`.
struct AnalysisView: View {
    var session: ReviewSession
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var explorer: MoveExplorer
    @State private var position = ScrollPosition(edge: .top)
    @State private var scroll = ScrollMemory()
    /// Das Brett ist so klein, wie es wird.
    @State private var isSmall = false
    /// Der große Verlauf ist verdeckt, Zug und schmaler Verlauf stehen neben dem Brett.
    @State private var showsSummary = false
    /// Höhe des großen Verlaufs, wächst mit der Schrift.
    @State private var graphHeight: CGFloat = 72
    /// Der Nutzer liest in der Zugtabelle. Dann bleibt sie stehen, auch wenn der Inhalt darüber höher oder niedriger wird.
    @State private var isBrowsing = false
    /// Zeile der Zugtabelle, zu der es nach einem Schritt geht.
    @State private var nextRow: MoveTable.Row?
    @State private var hasStarted = false

    init(session: ReviewSession) {
        self.session = session
        _explorer = State(initialValue: MoveExplorer(session: session))
    }

    var body: some View {
        ScrollViewReader { reader in
            GeometryReader { proxy in
                // Auch auf dem kleinsten iPhone sind darunter schon ohne Rollen die ersten Züge zur Wahl zu sehen.
                let share = typeSize.isAccessibilitySize ? 0.34 : 0.46
                page(Stage(width: proxy.size.width, side: max(0, min(proxy.size.width - 32, proxy.size.height * share, 460))), height: proxy.size.height)
            }
            .coordinateSpace(.named(Stage.space))
            .safeAreaBar(edge: .bottom, spacing: 0) { controls(onStep: follow) }
            .onChange(of: nextRow) { _, row in
                guard let row else { return }
                nextRow = nil
                // Erst gleicht `hold` die neue Höhe darüber aus, sonst nähme es dieser Fahrt das Ziel.
                afterLayout { withAnimation(.page) { reader.scrollTo(row, anchor: .center) } }
            }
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
        }
        .onChange(of: session.tour.highlightsOnly) { _, value in model.settings.highlightsOnly = value }
        .task(id: explorer.path) { await explorer.look() }
        .task {
            guard !model.settings.explained.contains(.analysis), (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            model.explainer = .analysis
        }
    }

    /// Zu zweit spricht niemand mit „du“.
    private var viewpoint: String? { session.record.isTwoPlayer ? session.record.name(of: session.side) : nil }

    private func page(_ stage: Stage, height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header(stage).zIndex(1)
                graph()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { graphHeight = $0 }
                    .padding(.horizontal, 16).padding(.bottom, 8)
                details(stage, height: height)
            }
        }
        .scrollPosition($position)
        // Oben steht das Brett und deckt selbst zu, was darunter durchrollt. Der weiche Rand machte nur seine oberste Reihe unscharf.
        .scrollEdgeEffectHidden(true, for: .top)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            scroll.offset = offset
            if isSmall != (offset >= stage.travel) { isSmall.toggle() }
            if showsSummary != (offset > stage.travel + graphHeight) { showsSummary.toggle() }
        }
        .onScrollPhaseChange { last, phase in
            // Eigene Fahrten sagen nichts darüber, was der Nutzer liest.
            if phase == .idle { isBrowsing = scroll.isAtTable && (isBrowsing || last != .animating) }
        }
    }

    // MARK: - Brett

    private func header(_ stage: Stage) -> some View {
        let side = max(0, stage.side - 2 * BoardFrame.rim), graphHeight = graphHeight
        return Color.clear
            .frame(height: stage.side + Stage.gap)
            // Deckt zu, was unter dem kleinen Brett durchrollt, bis hinauf hinter die Kopfleiste.
            .overlay(alignment: .bottom) {
                Color.ground
                    .frame(height: stage.side + Stage.gap + 200)
                    .frame(height: stage.side + Stage.gap, alignment: .bottom)
                    .visualEffect { content, proxy in content.offset(y: max(0, stage.offset(proxy) - stage.travel)) }
            }
            // Darunter läuft der Text weich aus, aber erst, wenn etwas durchrollt. Sonst läge der Auslauf auf der Zeile über dem Verlauf.
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).offset(y: 16)
                    .frame(height: stage.side + Stage.gap, alignment: .bottom)
                    .visualEffect { content, proxy in
                        let hidden = max(0, stage.offset(proxy) - stage.travel)
                        return content.offset(y: hidden).opacity(min(hidden / 16, 1))
                    }
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                summary
                    .frame(width: max(0, stage.width - stage.small - 44), height: stage.small)
                    .padding(.leading, stage.small + 28)
                    .visualEffect { content, proxy in
                        // Erst wenn der große Verlauf darunter verschwunden ist, sonst stünde er kurz doppelt da.
                        let offset = stage.offset(proxy)
                        return content.offset(y: offset).opacity(min(max((offset - stage.travel - graphHeight) / 24, 0), 1))
                    }
                    .allowsHitTesting(showsSummary)
                    .accessibilityHidden(!showsSummary)
            }
            .overlay(alignment: .topLeading) {
                board
                    .frame(width: side, height: side)
                    .boardFrame()
                    .overlay { if isSmall { enlarge } }
                    .visualEffect { content, proxy in
                        let offset = stage.offset(proxy), share = stage.travel > 0 ? min(offset / stage.travel, 1) : 0
                        return content
                            .scaleEffect(1 - share * (1 - stage.scale), anchor: .topLeading)
                            .offset(x: stage.inset + (16 - stage.inset) * share, y: offset)
                    }
            }
    }

    private var board: some View {
        let place = explorer.place
        return ReviewBoard(session: session, scene: BoardScene(stand: .init(ply: place.ply, showing: place.showing)),
                           legalMoves: { explorer.position.legalMoves(from: $0) }, onMove: isSmall ? nil : { move in explore { $0.play(move) } })
            .environment(\.isBoardOnPage, true)
    }

    /// Für den Finger sind die Felder des kleinen Bretts zu klein.
    private var enlarge: some View {
        Button(action: toTop) { Color.clear.contentShape(Rectangle()) }.accessibilityLabel("Großes Brett zeigen")
    }

    /// Steht neben dem kleinen Brett: welcher Zug, was er bewirkt.
    private var summary: some View {
        let shown = headline
        return VStack(alignment: .leading, spacing: 4) {
            if let caption = shown.caption { Text(caption).font(.footnote.weight(.semibold)).foregroundStyle(shown.color).lineLimit(1) }
            Text(shown.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            Spacer(minLength: 0)
            // Behält seine Höhe, sonst schrumpft die Zeile darüber, obwohl Platz ist.
            graph(isNarrow: true).fixedSize(horizontal: false, vertical: true)
        }
        .minimumScaleFactor(0.6)
        // Neben dem Brett ist nur so viel Platz. Größer stünde hier „Bauer schlägt den…“, in voller Größe steht der Zug auf der Seite.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headline: (caption: String?, color: Color, title: String) {
        if explorer.isOffGame, let move = explorer.position.lastMove { return ("Ausprobiert", .inkMuted, MoveWording(move).text) }
        guard let move = session.shownMove else { return (nil, .inkMuted, start) }
        let heading = MoveHeading(session: session, move: move)
        return (heading.caption, heading.color, MoveWording(session.game.moves[move.ply]).text)
    }

    private var start: String { session.record.startsFromPosition ? "Ausgangsstellung" : "Grundstellung" }

    @ViewBuilder private func graph(isNarrow: Bool = false) -> some View {
        if let review = session.record.review {
            WinGraph(review: review, highlights: session.highlights, player: session.side, name: viewpoint, isNarrow: isNarrow,
                     ply: session.ply, chance: explorer.winChance, score: explorer.score, isOver: explorer.position.isOver, select: browse)
        }
    }

    // MARK: - Darunter

    private func details(_ stage: Stage, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                shownMove
                    .onGeometryChange(for: Covered.self) {
                        Covered(height: $0.size.height, isCovered: $0.frame(in: .named(Stage.space)).maxY < stage.small + Stage.gap)
                    } action: { old, new in
                        if old.isCovered, !isBrowsing { hold(new.height - old.height) }
                    }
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
                if isBrowsing { hold(new - old) }
            }
            if let review = session.record.review {
                MoveTable(session: session, review: review, ply: explorer.isOffGame ? nil : session.ply) { ply in
                    isBrowsing = true
                    browse(to: ply)
                }
                .onGeometryChange(for: Bool.self) { $0.frame(in: .named(Stage.space)).minY < height / 2 } action: { scroll.isAtTable = $1 }
                JudgementTable(session: session, review: review)
            }
        }
        .padding(16)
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
                Text(start).font(.body.weight(.semibold))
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

    @ViewBuilder private func controls(onStep: @escaping () -> Void) -> some View {
        if explorer.isOffGame {
            StepBar(back: { explorer.goBack() }) {
                Button("Zur Partie") { explorer.returnToGame() }.buttonStyle(.primary)
            }
            .sensoryFeedback(.selection, trigger: explorer.path)
        } else {
            TourControls(session: session, finishTitle: "Von vorn", finish: { session.tour.restart(); toTop() }, onStep: onStep)
        }
    }

    // MARK: - Bewegen

    /// Neben der Partie. Was es dazu zu sagen gibt, steht über der Zugtabelle.
    private func explore(_ step: (MoveExplorer) -> Void) {
        step(explorer)
        if isBrowsing { toTop() }
    }

    private func toTop() {
        isBrowsing = false
        if scroll.offset > 0 { withAnimation(.page) { position.scrollTo(edge: .top) } }
    }

    private func browse(to ply: Int) {
        explorer.returnToGame()
        session.tour.show(ply: ply)
    }

    /// Wer beim Weiterblättern die Zugtabelle liest, behält dort den gezeigten Zug im Blick.
    private func follow() {
        guard isBrowsing, session.ply > 0 else { return }
        nextRow = MoveTable.Row(number: session.game.moves[session.ply - 1].number)
    }

    /// Gleicht aus, was weiter oben höher oder niedriger geworden ist. Ohne Fahrt, sonst sähe man den Sprung.
    private func hold(_ change: CGFloat) {
        if scroll.offset > 0 { position.scrollTo(y: max(0, scroll.offset + change)) }
    }
}

/// Maße des Bretts, das beim Rollen kleiner wird und oben stehen bleibt.
private struct Stage {
    static let space = "analyse"
    static let gap: CGFloat = 8

    var width: CGFloat
    /// Brett samt Rahmen, solange oben nichts weggerollt ist.
    var side: CGFloat

    var small: CGFloat { min(side, max(side / 2, 150)) }
    var scale: CGFloat { side > 0 ? small / side : 1 }
    /// So weit rollt die Seite, bis das Brett klein ist. Seine Unterkante läuft bis dahin mit dem Inhalt mit.
    var travel: CGFloat { side - small }
    var inset: CGFloat { (width - side) / 2 }

    /// Wie weit gerollt ist. Zieht man über den Anfang hinaus, folgt das Brett der Seite.
    func offset(_ proxy: GeometryProxy) -> CGFloat { max(0, -proxy.frame(in: .named(Self.space)).minY) }
}

/// Lage der Seite. Kein Zustand der Ansicht, sonst entstünde sie beim Rollen in jedem Bild neu.
@MainActor private final class ScrollMemory {
    var offset: CGFloat = 0
    /// Die Zugtabelle nimmt mindestens die untere Hälfte ein.
    var isAtTable = false
}

private struct Covered: Equatable {
    var height: CGFloat
    /// Unter dem kleinen Brett durchgerollt.
    var isCovered: Bool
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
    /// Ziel beim Mitrollen.
    struct Row: Hashable {
        var number: Int
    }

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
                        Text("\(row.number).").foregroundStyle(Color.inkMuted).gridColumnAlignment(.trailing).id(Row(number: row.number))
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

/// Wie oft jede Einstufung vorkam, beide Seiten nebeneinander. Was nie vorkam, fehlt.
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
            ForEach(MoveJudgement.allCases.filter { review.count($0, for: .white) + review.count($0, for: .black) > 0 }, id: \.self) { judgement in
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
    /// Neben dem kleinen Brett ist nur für einen Wert Platz.
    var isNarrow = false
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
                // Wessen Gewinnchance es ist, steht am großen Verlauf. Hier reicht der Platz dafür nicht.
                Text(isNarrow ? "Gewinnchance" : title).foregroundStyle(Color.inkMuted)
                Text(chance.map { "\(Int($0.rounded())) %" } ?? "…").fontWeight(.semibold)
                Spacer(minLength: 8)
                // Auch bei sehr großer Schrift reicht die Zeile nur für einen. Der andere steht ebenso unter „Züge zur Wahl“.
                if !isOver, !isNarrow, !typeSize.isAccessibilitySize {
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
            WinCurve(values: values, marks: marks, ply: ply)
                .contentShape(Rectangle())
                .gesture(SidewaysPan { pick($0, proxy.size) })
                .onTapGesture { pick(markNear($0.x, proxy.size) ?? $0.x, proxy.size) }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .panel(12)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(values.indices.contains(ply) ? "\(Int(values[ply].rounded())) Prozent" : "")
        .accessibilityAdjustableAction { select(ply + ($0 == .increment ? 1 : -1)) }
    }

    /// Stellen, die sich lohnen: die Highlights und jeder weitere Fehler des Nutzers.
    private var marks: [(ply: Int, color: Color)] {
        let kinds = Dictionary(highlights.map { ($0.ply, $0.kind.color) }) { first, _ in first }
        return review.moves.compactMap { move in
            // Ein Fehler hat dieselbe Farbe wie sein Zeichen in der Tabelle.
            if let color = kinds[move.ply] { return (move.ply, move.judgement.color ?? color) }
            return move.side == player && [.mistake, .blunder].contains(move.judgement) ? (move.ply, move.judgement.color ?? .ink) : nil
        }
    }

    /// In langen Partien liegen die Züge enger als ein Finger breit ist. Getippt gilt deshalb der nächste Punkt.
    private func markNear(_ x: CGFloat, _ size: CGSize) -> CGFloat? {
        marks.map { size.width * CGFloat($0.ply + 1) / CGFloat(max(review.moves.count, 1)) }
            .filter { abs($0 - x) <= 22 }
            .min { abs($0 - x) < abs($1 - x) }
    }

    private func pick(_ x: CGFloat, _ size: CGSize) { select(Int((x / size.width * CGFloat(review.moves.count)).rounded())) }
}

/// Die Kurve selbst: 100 ist oben, die Mitte gestrichelt.
struct WinCurve: View {
    /// Gewinnchance vor dem ersten und nach jedem Zug.
    var values: [Double]
    /// Punkte auf der Kurve, je Zug mit seiner Farbe.
    var marks: [(ply: Int, color: Color)]
    var ply: Int
    var thickness: CGFloat = 1.5

    var body: some View {
        Canvas { context, size in
            func x(_ ply: Int) -> CGFloat { size.width * CGFloat(ply) / CGFloat(max(values.count - 1, 1)) }
            let points = values.enumerated().map { CGPoint(x: x($0), y: size.height * (1 - $1 / 100)) }
            let radius = 2.5 + thickness
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            points.forEach { area.addLine(to: $0) }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            context.fill(area, with: .color(.ink.opacity(0.16)))
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.ink), style: .init(lineWidth: thickness, lineJoin: .round))
            var middle = Path()
            middle.addLines([CGPoint(x: 0, y: size.height / 2), CGPoint(x: size.width, y: size.height / 2)])
            context.stroke(middle, with: .color(.inkMuted.opacity(0.5)), style: .init(lineWidth: 1, dash: [3, 4]))
            var cursor = Path()
            cursor.addLines([CGPoint(x: x(ply), y: 0), CGPoint(x: x(ply), y: size.height)])
            context.stroke(cursor, with: .color(.ink), lineWidth: 1)
            for (index, color) in marks where points.indices.contains(index + 1) {
                // Am Rand bleibt der Punkt ganz zu sehen.
                let point = CGPoint(x: min(max(points[index + 1].x, radius), size.width - radius), y: min(max(points[index + 1].y, radius), size.height - radius))
                context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(color))
            }
        }
    }
}

/// Waagerechtes Streichen. Beginnt der Finger senkrecht, rollt die Seite: Eine `DragGesture` ließe ihr das hier nicht.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.state == .began || recognizer.state == .changed { onChange(context.converter.localLocation.x) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }
    }
}
