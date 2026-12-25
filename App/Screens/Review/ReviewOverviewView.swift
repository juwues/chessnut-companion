import Analysis
import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Einstieg in die Auswertung: Fazit, Vergleich mit dem Gegner, dann einer von zwei Wegen.
struct ReviewOverviewView: View {
    var session: ReviewSession
    @Environment(AppModel.self) private var model

    private var record: GameRecord { session.record }
    private var side: Side { record.playerSide }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statement
                if let review = record.review {
                    ComparisonTable(own: review.stats(for: side), other: review.stats(for: side.opposite))
                    GameDetails(record: record)
                }
            }
            .padding(16)
            .animation(.page, value: session.state == .done)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { ways }
        .screen()
        .navigationTitle("Auswertung")
        // Der Titel rollt mit dem Inhalt weg.
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { share } }
        .onAppear { session.startReview() }
    }

    @ViewBuilder private var statement: some View {
        switch session.state {
        case .idle, .running:
            let progress = if case .running(let value) = session.state { value } else { 0.0 }
            CoachBubble(style: .large, mood: .thinking, title: result) {
                Text("Ich sehe mir jeden Zug an. Das dauert nur einen Moment.").fixedSize(horizontal: false, vertical: true)
                ProgressView(value: progress).tint(Color.active).accessibilityLabel("Fortschritt")
            }
            .transition(.page)
        case .failed:
            CoachBubble(style: .large, mood: .concerned, title: result) {
                Text("Die Auswertung ist abgebrochen.")
                Button("Noch einmal") { session.startReview() }.buttonStyle(.compact)
            }
        case .done:
            if let verdict = session.verdict {
                VStack(alignment: .leading, spacing: 12) {
                    CoachBubble(style: .large, mood: record.outcome?.winner == side ? .pleased : .calm, title: verdict.title) {
                        CoachParagraphs(verdict.text)
                    }
                    Text(result).font(.subheadline).foregroundStyle(Color.inkMuted)
                }
                .background(Color.ground)
                .compositingGroup()
                .zIndex(1)
                .transition(.page)
            }
        }
    }

    private var result: String {
        let title = record.outcome?.title(for: side) ?? "Partie"
        return "\(title) gegen \(record.opponent.engineName)"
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
        if let url = record.lichessURL ?? model.records.first(where: { $0.id == record.id })?.lichessURL {
            Link("Lichess", destination: url)
        } else if let pgn = try? record.pgn(playerName: model.settings.lichessName ?? "Ich") {
            ShareLink(item: pgn).accessibilityLabel("Partie teilen")
        }
    }
}

/// Womit und wann gespielt wurde. Steht am Ende, weil es für die Auswertung selbst keine Rolle spielt.
private struct GameDetails: View {
    var record: GameRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details").font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows, id: \.title) { row in
                    if row.title != rows.first?.title { Divider().overlay(Color.hairline) }
                    LabeledContent(row.title) { Text(row.value).foregroundStyle(Color.ink).multilineTextAlignment(.trailing) }
                        .foregroundStyle(Color.inkMuted)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .panel()
        }
    }

    private var rows: [(title: String, value: String)] {
        let engine: (String, String) = switch record.opponent {
        case .maia(let model, let elo): ("Maia 3, Modell „\(model.title)“", "\(elo) Elo")
        case .stockfish(let elo?): ("Stockfish", "\(elo) Elo")
        case .stockfish(nil): ("Stockfish", "Volle Stärke")
        }
        return [
            ("Engine", engine.0), ("Spielstärke", engine.1),
            ("Deine Farbe", record.playerSide == .white ? "Weiß" : "Schwarz"),
            ("Gespielt am", record.startedAt.formatted(.dateTime.day().month(.wide).year())),
        ]
    }
}

/// Spieler und Gegner nebeneinander. Der bessere Wert steht fett.
private struct ComparisonTable: View {
    var own: SideStats
    var other: SideStats
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                // Bei sehr großer Schrift bliebe neben zwei Wertspalten kein Platz für die Bezeichnung.
                if typeSize.isAccessibilitySize { stacked } else { table }
            }
            .padding(16)
            .panel()
            Text("Genauigkeit zeigt, wie nah die Züge an den besten Zügen lagen. Chancen sind Fehler der anderen Seite.")
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Row { var title: String; var own: String; var other: String; var lead: Double }

    private var rows: [Row] {
        var rows = [
            Row(title: "Genauigkeit", own: percent(own.accuracy), other: percent(other.accuracy), lead: own.accuracy.rounded() - other.accuracy.rounded()),
            Row(title: "Bester Zug gefunden", own: percent(share(own)), other: percent(share(other)), lead: share(own).rounded() - share(other).rounded()),
            Row(title: "Fehler", own: "\(own.errors)", other: "\(other.errors)", lead: Double(other.errors - own.errors)),
        ]
        if own.chances + other.chances > 0 { rows.append(Row(title: "Chancen genutzt", own: chances(own), other: chances(other), lead: 0)) }
        return rows
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Text("Im Vergleich").font(.headline)
                Text("Du").gridColumnAlignment(.trailing)
                Text("Gegner").gridColumnAlignment(.trailing)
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
                    Text(row.own).fontWeight(row.lead > 0 ? .bold : .regular).monospacedDigit().accessibilityHidden(true)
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
                    value("Du", row.own, isBold: row.lead > 0)
                    value("Gegner", row.other, isBold: row.lead < 0)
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

    private func spoken(_ row: Row) -> String { "\(row.title): du \(row.own), Gegner \(row.other)" }
    private func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }
    private func share(_ stats: SideStats) -> Double { stats.moves == 0 ? 0 : 100 * Double(stats.bestMoves) / Double(stats.moves) }
    private func chances(_ stats: SideStats) -> String { stats.chances == 0 ? "keine" : "\(stats.chancesUsed) von \(stats.chances)" }
}
