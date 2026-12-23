import Analysis
import ChessDomain
import Coach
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
                    ComparisonTable(own: review.stats(for: side), other: review.stats(for: side.opposite), opponent: record.opponent.displayName)
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { ways }
        .screen()
        .navigationTitle("Auswertung")
        .navigationBarTitleDisplayMode(.inline)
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
        case .failed:
            CoachBubble(style: .large, mood: .concerned, title: result) {
                Text("Die Auswertung ist abgebrochen.")
                Button("Noch einmal") { session.startReview() }.buttonStyle(.compact)
            }
        case .done:
            if let verdict = session.verdict {
                VStack(alignment: .leading, spacing: 12) {
                    CoachBubble(style: .large, mood: record.outcome?.winner == side ? .pleased : .calm, title: verdict.title) {
                        Text(session.summary ?? verdict.text).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(result).font(.subheadline).foregroundStyle(Color.inkMuted)
                }
            }
        }
    }

    private var result: String {
        let title = record.outcome?.title(for: side) ?? "Partie"
        return "\(title) gegen \(record.opponent.displayName)"
    }

    private var ways: some View {
        VStack(spacing: 8) {
            Button("Mit dem Coach durchgehen") {
                session.tour.restart()
                model.path.append(.guidedReview(record.id))
            }
            .buttonStyle(.primary)
            Button("Vollständige Analyse") {
                session.tour.restart()
                model.path.append(.analysis(record.id))
            }
            .buttonStyle(.secondary)
        }
        .disabled(session.state != .done)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.ground)
    }

    @ViewBuilder private var share: some View {
        if let url = record.lichessURL ?? model.records.first(where: { $0.id == record.id })?.lichessURL {
            Link("Lichess", destination: url)
        } else if let pgn = try? record.pgn(playerName: model.settings.lichessName ?? "Ich") {
            ShareLink(item: pgn).accessibilityLabel("Partie teilen")
        }
    }
}

/// Spieler und Gegner nebeneinander. Der bessere Wert steht fett.
private struct ComparisonTable: View {
    var own: SideStats
    var other: SideStats
    var opponent: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
                GridRow {
                    Text("Im Vergleich").font(.headline)
                    Text("Du").gridColumnAlignment(.trailing)
                    Text(opponent).multilineTextAlignment(.trailing).gridColumnAlignment(.trailing)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.bottom, 8)
                row("Genauigkeit", percent(own.accuracy), percent(other.accuracy), lead: own.accuracy.rounded() - other.accuracy.rounded())
                row("Bester Zug gefunden", percent(share(own)), percent(share(other)), lead: share(own).rounded() - share(other).rounded())
                row("Fehler", "\(own.errors)", "\(other.errors)", lead: Double(other.errors - own.errors))
                if own.chances + other.chances > 0 {
                    row("Chancen genutzt", chances(own), chances(other), lead: 0)
                }
            }
            .padding(16)
            .panel()
            Text("Genauigkeit zeigt, wie nah die Züge an den besten Zügen lagen. Chancen sind Fehler der anderen Seite.")
                .font(.footnote)
                .foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func row(_ title: String, _ own: String, _ other: String, lead: Double) -> some View {
        Divider().overlay(Color.hairline)
        GridRow {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
                // Einmal vollständig vorgelesen statt drei loser Zellen.
                .accessibilityLabel("\(title): du \(own), \(opponent) \(other)")
            Text(own).fontWeight(lead > 0 ? .bold : .regular).monospacedDigit().accessibilityHidden(true)
            Text(other).fontWeight(lead < 0 ? .bold : .regular).monospacedDigit().accessibilityHidden(true)
        }
    }

    private func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }
    private func share(_ stats: SideStats) -> Double { stats.moves == 0 ? 0 : 100 * Double(stats.bestMoves) / Double(stats.moves) }
    private func chances(_ stats: SideStats) -> String { stats.chances == 0 ? "keine" : "\(stats.chancesUsed) von \(stats.chances)" }
}
