import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

// Was sich in der vollständigen Analyse unter das Brett legt oder aus der Kopfleiste kommt.

extension MoveFilter.Kind {
    var title: String {
        switch self {
        case .all: "Alle Züge"
        case .highlights: "Highlights"
        case .errors: "Fehler, auch kleine"
        case .strengths: "Starke Züge"
        }
    }

    var noun: (one: String, many: String) {
        switch self {
        case .all: ("Zug", "Züge")
        case .highlights: ("Highlight", "Highlights")
        case .errors: ("Fehler", "Fehler")
        case .strengths: ("starker Zug", "starke Züge")
        }
    }

    var next: String {
        switch self {
        case .all: "Nächster Zug"
        case .highlights: "Nächstes Highlight"
        case .errors: "Nächster Fehler"
        case .strengths: "Nächster starker Zug"
        }
    }

    var previous: String {
        switch self {
        case .all: "Vorheriger Zug"
        case .highlights: "Vorheriges Highlight"
        case .errors: "Vorheriger Fehler"
        case .strengths: "Vorheriger starker Zug"
        }
    }
}

/// Welche Züge Liste und Verlauf zeigen, und bei welchen davon die Pfeile halten. Was in dieser Partie nicht vorkommt, ist gesperrt.
struct FilterMenu: View {
    var session: ReviewSession
    @Binding var filter: MoveFilter

    var body: some View {
        Menu {
            Group {
                if session.record.isTwoPlayer {
                    // „Gewinnchance für“, Highlights und Jess meinen immer eine Seite. Hier lässt sie sich wechseln.
                    Section("Aus Sicht von") {
                        ForEach(Side.allCases, id: \.self) { side in
                            Toggle(session.record.name(of: side), isOn: Binding { session.side == side } set: { _ in session.look(from: side) })
                        }
                    }
                }
                ForEach(MoveFilter.Kind.allCases, id: \.self) { kind in
                    let count = session.plies(matching: MoveFilter(kind, ownOnly: filter.ownOnly)).count
                    Toggle("\(kind.title) (\(count))", isOn: Binding { filter.kind == kind } set: { _ in filter.kind = kind })
                        .disabled(count == 0 && filter.kind != kind)
                }
                Divider()
                Toggle(session.record.isTwoPlayer ? "Nur Züge von \(session.record.name(of: session.side))" : "Nur meine Züge", isOn: $filter.ownOnly)
                    .menuActionDismissBehavior(.disabled)
            }
            // Mit dem Schalterstil der App wären die Einträge im Menü gesperrt.
            .toggleStyle(.automatic)
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(filter.isActive ? Color.ground : Color.ink)
                .frame(width: 32, height: 32)
                // Die Kopfleiste hellt Farben auf, Weiß auf `active` wäre im Dunkeln zu blass.
                .background(filter.isActive ? Color.action : .clear, in: .circle)
        }
        .accessibilityLabel("Filter")
        .accessibilityValue(filter.isActive ? (filter.ownOnly ? "\(filter.kind.title), nur eigene" : filter.kind.title) : "Aus")
    }
}

/// Züge der Partie mit Einstufung, so weit der Filter sie zeigt, und zuletzt die Einstufungen beider Seiten.
struct MoveList: View {
    var session: ReviewSession
    var filter: MoveFilter
    /// Gezeigte Stellung.
    var ply: Int
    var select: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let review = session.record.review {
                        if rows(review).isEmpty {
                            Text("Dazu gibt es in dieser Partie keinen Zug.").foregroundStyle(Color.inkMuted)
                        } else {
                            table(review)
                        }
                        JudgementTable(session: session, review: review)
                    }
                }
                .padding(16)
            }
            // Wer die Liste öffnet, will sehen, wo er steht.
            .onAppear { if ply > 0 { reader.scrollTo(session.game.moves[ply - 1].number, anchor: .center) } }
        }
    }

    private func table(_ review: GameReview) -> some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 0) {
            ForEach(rows(review), id: \.number) { row in
                GridRow {
                    Text("\(row.number).").foregroundStyle(Color.inkMuted).gridColumnAlignment(.trailing).id(row.number)
                    cell(row.white)
                    cell(row.black)
                }
            }
        }
        .monospacedDigit()
    }

    private func rows(_ review: GameReview) -> [(number: Int, white: ReviewedMove?, black: ReviewedMove?)] {
        let plies = Set(session.plies(matching: filter))
        return Dictionary(grouping: review.moves.filter { plies.contains($0.ply) }) { session.game.moves[$0.ply].number }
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
                    if !typeSize.isAccessibilitySize { FieldPiece(piece: wording.piece, size: 26) }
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
    @ScaledMetric private var scale: CGFloat = 1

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
                    HStack(spacing: 8) {
                        // Das Zeichen steht vorn, als Legende zur Liste. Hinter dem Wort läse es sich wie ein Satzzeichen.
                        Text(judgement.glyph).fontWeight(.semibold).foregroundStyle(judgement.color ?? .clear).frame(width: 24 * scale, alignment: .leading)
                        Text(judgement.title)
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

/// Jess zu einem einzelnen Zug, mit denselben Fragen wie in der Besprechung. Vor dem ersten Zug geht es um die ganze Partie.
struct MoveTalk: View {
    var session: ReviewSession
    var explorer: MoveExplorer
    var ply: Int
    /// Ob gerade der bessere Zug auf dem Brett steht. Ein Wert, damit der Knopf beim Schließen nicht noch seinen Text wechselt.
    var isOffGame: Bool
    /// Wovon Jess zuletzt gesprochen hat, für das Brett darüber.
    @Binding var topic: ReviewQuestion?
    /// Beim Öffnen festgehalten, damit die Fassung des Modells nicht beim Lesen den Text austauscht.
    @State private var moment: CoachMoment?
    @State private var advice: String?
    @State private var asked: [ReviewQuestion] = []
    @State private var newest: AskedQuestion?
    @State private var answerFrame: CGRect?
    /// Wohin gerollt wird, sobald der Inhalt hoch genug dafür ist.
    @State private var pending: CGFloat?
    @State private var extent = ScrollExtent()
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let highlight = session.highlights.first { $0.ply == ply - 1 }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CoachBubble(mood: highlight?.kind.mood ?? .calm, title: ply == 0 ? session.verdict?.title : session.bubbleTitle(moment, highlight: nil)) {
                    CoachParagraphs((ply == 0 ? session.summary : moment?.message.text) ?? "")
                }
                if ply > 0 {
                    QuestionSection(session: session, ply: ply, asked: asked, newest: $newest, answerFrame: $answerFrame, stand: nil) { question in
                        if !asked.contains(question) { asked.append(question) }
                        topic = question
                        // Die übrigen Antworten handeln vom gespielten Zug, also gehört er dazu aufs Brett.
                        if question == .better { showBetter() } else { explorer.returnToGame() }
                    } ownAnswer: { _ in
                        CoachBubble { CoachParagraphs(advice ?? "") }
                        MoveSwitch(onward: isOffGame ? nil : "Besseren Zug zeigen") {
                            if explorer.isOffGame { explorer.returnToGame() } else { showBetter() }
                        }
                    }
                }
            }
            .padding(16)
            // Der letzte Knopf soll nicht im Bereich des Home-Balkens enden.
            .padding(.bottom, 16)
            .coordinateSpace(.drawerText)
            .background { ScrollProbe(extent: extent) { scrollToAnswer() } }
        }
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase in if phase == .interacting { pending = nil } }
        .onChange(of: answerFrame) { old, frame in
            // Die neue Frage rückt nach oben, damit ihre Antwort ganz zu lesen ist.
            // Beim Rollen schwankt die Lage um Bruchteile. Ohne Spielraum begänne die Fahrt dabei immer wieder von vorn.
            guard let frame, old.map({ abs($0.minY - frame.minY) > 1 || abs($0.height - frame.height) > 1 }) ?? true else { return }
            pending = max(0, frame.minY - 16)
            scrollToAnswer()
        }
        .onAppear {
            moment = session.shownMoment
            advice = session.betterAdvice
            // Antworten des Modells bleiben erhalten, sie kosten jedes Mal eine Anfrage.
            asked = session.answers.filter { $0.ply == ply }.map { .coach($0.question) }
            topic = asked.last
        }
    }

    /// Bei kurzen Antworten reicht der Inhalt nicht bis ans Ziel, dann geht es bis ans Ende. Wächst er noch, folgt die Fahrt.
    private func scrollToAnswer() {
        afterLayout {
            guard let target = pending else { return }
            if extent.limit >= target { pending = nil }
            withAnimation(reduceMotion ? nil : .page) { position.scrollTo(y: max(0, min(target, extent.limit))) }
        }
    }

    private func showBetter() { if let best = session.betterMove(at: ply) { explorer.show(best) } }
}
