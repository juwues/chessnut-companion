import Analysis
import ChessDomain
import Coach
import PlaySession
import SwiftUI

/// Einstieg in die Auswertung: welche Partie das ist, was der Coach dazu sagt, Vergleich mit dem Gegner, dann einer von zwei Wegen.
struct ReviewOverviewView: View {
    var session: ReviewSession
    @Environment(AppModel.self) private var model
    /// Der Coach hat hier eben noch gerechnet und geht aus dem Überlegen in sein Fazit über.
    @State private var hasSeenAnalysis = false
    @State private var explainedOpening: OpeningNote?

    private var record: GameRecord { session.record }
    private var side: Side { session.side }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                identity
                if record.isTwoPlayer { viewpoint }
                statement
                if let review = record.review {
                    // Zu zweit bleibt Weiß links, sonst tauschten beim Umschalten die Spalten.
                    let first = record.isTwoPlayer ? .white : side
                    ComparisonTable(own: review.stats(for: first), other: review.stats(for: first.opposite),
                                    ownName: record.name(of: first), otherName: record.name(of: first.opposite),
                                    usual: record.isTwoPlayer ? nil : model.progress.usualPlay(before: record))
                    DetailSection(rows: details, explanations: openingExplanation)
                }
            }
            .padding([.horizontal, .bottom], 16)
            // Das Ergebnis gehört zum Titel der Seite, nicht zum Coach darunter.
            .padding(.top, 4)
            .animation(.page, value: session.state == .done)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { ways }
        .screen()
        .navigationTitle("Partiedetails")
        // Der Titel rollt mit dem Inhalt weg.
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { share } }
        .onAppear { session.startReview() }
        .sheet(item: $explainedOpening) { OpeningSheet(note: $0, bottom: side) }
    }

    /// Steht vom ersten Moment an da, auch solange der Coach noch rechnet.
    private var identity: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(record.resultTitle).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let text = record.resultText { Text(text).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if record.isImported { boardNote }
        }
    }

    /// Zu zweit gehört die Auswertung beiden. „Du“ meint in allen Texten, wer hier gewählt ist.
    private var viewpoint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Der Coach spricht mit").font(.headline)
            SegmentedChoice(options: Side.allCases, selection: Binding { session.side } set: { session.look(from: $0) }) { record.name(of: $0) }
        }
    }

    @ViewBuilder private var statement: some View {
        switch session.state {
        case .idle, .running:
            let progress = if case .running(let value) = session.state { value } else { 0.0 }
            CoachBubble(style: .large, mood: .thinking, title: "Ich sehe mir jeden Zug an") {
                Text("Das dauert nur einen Moment.").fixedSize(horizontal: false, vertical: true)
                ProgressView(value: progress).tint(Color.active).accessibilityLabel("Fortschritt")
            }
            .transition(.page)
            .onAppear { hasSeenAnalysis = true }
        case .failed:
            CoachBubble(style: .large, mood: .concerned, title: "Das hat nicht geklappt") {
                Text("Die Auswertung ist abgebrochen.")
                Button("Noch einmal") { session.startReview() }.buttonStyle(.compact)
            }
        case .done:
            if let verdict = session.verdict {
                CoachBubble(style: .large, mood: record.outcome?.winner == side ? .pleased : .calm, former: hasSeenAnalysis ? .thinking : .calm, title: verdict.title) {
                    CoachParagraphs("\(verdict.text)\n\n\(LocalCoach.outlook(session.highlights, errors: record.review?.stats(for: side).errors ?? 0))")
                }
                .background(Color.ground)
                .compositingGroup()
                .zIndex(1)
                .transition(.page)
            }
        }
    }

    private var lichessURL: URL? { record.lichessURL ?? model.gameLibrary[record.id]?.lichessURL }

    /// Was die Aufzeichnung des Bretts offenlässt.
    @ViewBuilder private var boardNote: some View {
        // Bei Lichess lässt sich das Ergebnis nicht mehr ändern.
        let asksForOutcome = session.canEnterOutcome && lichessURL == nil
        if asksForOutcome || record.origin?.isCutShort == true {
            VStack(alignment: .leading, spacing: 12) {
                if record.origin?.isCutShort == true {
                    let last = (record.moves.count + 1) / 2
                    Text("Nach Zug \(last) passt die Aufzeichnung zu keinem erlaubten Zug mehr. Die Auswertung reicht bis dahin.")
                        .foregroundStyle(Color.inkMuted)
                }
                if asksForOutcome {
                    Menu(record.outcome == nil ? "Ergebnis eintragen" : "Ergebnis ändern") {
                        ForEach([GameOutcome.win(.white, .unknown), .draw(.agreement), .win(.black, .unknown)], id: \.self) { outcome in
                            Button(outcome.neutralTitle) { session.enter(outcome) }
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.compact)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var details: [(title: String, value: String)] {
        var rows = record.opponent.map { [("Gegner", "Computer"), ("Stärke", $0.strength)] } ?? [("Partie", "zu zweit")]
        if let online = record.online {
            rows = [("Gegner", online.opponentName + (online.opponentRating.map { ", Wertung \($0)" } ?? "")),
                    ("Partie", "über Lichess, \(online.isRated ? "gewertet" : "ungewertet")")]
        }
        if let opening = model.progress[record.id]?.opening { rows.append(("Eröffnung", opening.text(of: record.moves.count))) }
        if let engine = record.opponent?.engine { rows.append(("Engine", engine)) }
        if let handovers = record.handovers {
            let lines = handovers.enumerated().map { index, handover in
                let later = handovers[(index + 1)...].first { $0.side == handover.side }
                return handover.text(next: later.map(\.previous) ?? (record.isHuman(handover.side) ? nil : record.opponent))
            }
            rows.append(("Übergabe", lines.joined(separator: "\n")))
        }
        if let number = record.continuedFrom { rows.append(("Begonnen", "ab Zug \(number) einer anderen Partie")) }
        if record.isFromBoard { rows.append(("Begonnen", "ab einer Stellung vom physischen Brett")) }
        if !record.isTwoPlayer { rows.append(("Deine Farbe", record.playerSide == .white ? "Weiß" : "Schwarz")) }
        rows.append((record.isImported ? "Vom Brett geladen" : "Gespielt am", record.startedAt.formatted(.dateTime.day().month(.wide).year())))
        return rows
    }

    /// Ohne Text zu dieser Eröffnung bleibt die Zeile eine Angabe wie die anderen.
    private var openingExplanation: [String: () -> Void] {
        guard let name = model.progress[record.id]?.opening?.name, let note = OpeningBook.note(for: name) else { return [:] }
        return ["Eröffnung": { explainedOpening = note }]
    }

    private var ways: some View {
        VStack(spacing: 8) {
            NavigationLink("Mit dem Coach durchgehen", value: Route.guidedReview(record.id)).buttonStyle(.primary)
            NavigationLink("Vollständige Analyse", value: Route.analysis(record.id)).buttonStyle(.secondary)
        }
        .disabled(session.state != .done)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .bottomBar()
    }

    @ViewBuilder private var share: some View {
        if let url = lichessURL {
            Link("Lichess", destination: url)
        } else if let pgn = try? record.pgn(playerName: model.lichess.name ?? "Ich") {
            ShareLink(item: pgn).accessibilityLabel("Partie teilen")
        }
    }
}

/// Spieler und Gegner nebeneinander. Der bessere Wert steht fett.
private struct ComparisonTable: View {
    var own: SideStats
    var other: SideStats
    var ownName: String
    var otherName: String
    /// Eigener Schnitt der Partien davor. Fehlt zu zweit und solange es zu wenige sind.
    var usual: UsualPlay?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                // Bei sehr großer Schrift bliebe neben zwei Wertspalten kein Platz für die Bezeichnung.
                if typeSize.isAccessibilitySize { stacked } else { table }
            }
            .padding(16)
            .panel()
            Text(explanation)
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Row { var title: String; var own: String; var other: String; var lead: Double; var usual: String? }

    private var explanation: String {
        ["Genauigkeit zeigt, wie nah die Züge an den besten Zügen lagen.", hasChances ? "Chancen sind Fehler der anderen Seite." : nil,
         usual.map { "„Sonst“ ist dein Schnitt aus den \($0.games) Partien davor." }].compactMap(\.self).joined(separator: " ")
    }

    private var hasChances: Bool { own.chances + other.chances > 0 }

    private var rows: [Row] {
        var rows = [
            Row(title: "Genauigkeit", own: percent(own.accuracy), other: percent(other.accuracy), lead: own.accuracy.rounded() - other.accuracy.rounded(),
                usual: usual.map { percent($0.accuracy) }),
            Row(title: "Bester Zug gefunden", own: percent(share(own)), other: percent(share(other)), lead: share(own).rounded() - share(other).rounded(),
                usual: usual.map { percent($0.bestMoveShare) }),
            Row(title: "Fehler", own: "\(own.errors)", other: "\(other.errors)", lead: Double(other.errors - own.errors),
                usual: usual.map { $0.errors.formatted(.number.precision(.fractionLength(0...1))) }),
        ]
        if hasChances { rows.append(Row(title: "Chancen genutzt", own: chances(own), other: chances(other), lead: 0)) }
        return rows
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Text("Im Vergleich").font(.headline)
                Text(ownName).gridColumnAlignment(.trailing)
                Text(otherName).gridColumnAlignment(.trailing)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.bottom, 8)
            ForEach(rows, id: \.title) { row in
                Divider().overlay(Color.hairline)
                GridRow {
                    Text(row.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                        // Einmal vollständig vorgelesen statt drei loser Zellen.
                        .accessibilityLabel(spoken(row))
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(row.own).fontWeight(row.lead > 0 ? .bold : .regular)
                        if let usual = row.usual { Text("sonst \(usual)").font(.footnote).foregroundStyle(Color.inkMuted) }
                    }
                    .monospacedDigit()
                    .padding(.vertical, row.usual == nil ? 0 : 8)
                    .accessibilityHidden(true)
                    Text(row.other).fontWeight(row.lead < 0 ? .bold : .regular).monospacedDigit().accessibilityHidden(true)
                }
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(rows, id: \.title) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title).font(.headline)
                    value(ownName, row.own, isBold: row.lead > 0)
                    if let usual = row.usual { value("\(ownName) sonst", usual, isBold: false).foregroundStyle(Color.inkMuted) }
                    value(otherName, row.other, isBold: row.lead < 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func value(_ name: String, _ text: String, isBold: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Color.inkMuted)
            Spacer()
            Text(text).fontWeight(isBold ? .bold : .regular).monospacedDigit()
        }
    }

    private func spoken(_ row: Row) -> String { "\(row.title): \(ownName) \(row.own)\(row.usual.map { ", sonst \($0)" } ?? ""), \(otherName) \(row.other)" }
    private func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }
    private func share(_ stats: SideStats) -> Double { stats.moves == 0 ? 0 : 100 * Double(stats.bestMoves) / Double(stats.moves) }
    private func chances(_ stats: SideStats) -> String { stats.chances == 0 ? "keine" : "\(stats.chancesUsed) von \(stats.chances)" }
}
