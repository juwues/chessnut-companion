import Analysis
import PlaySession
import SwiftUI

/// Technische Angaben zu einer Partie, am Ende ihrer Seite.
struct GameDetails: View {
    var record: GameRecord
    @Environment(AppModel.self) private var model
    @State private var explainedOpening: OpeningNote?

    var body: some View {
        DetailSection(rows: rows, explanations: openingExplanation)
            .sheet(item: $explainedOpening) { OpeningSheet(note: $0, bottom: record.playerSide) }
    }

    /// Ohne Text zu dieser Eröffnung bleibt die Zeile eine Angabe wie die anderen.
    private var openingExplanation: [String: () -> Void] {
        guard let name = model.progress[record.id]?.opening?.name, let note = OpeningBook.note(for: name) else { return [:] }
        return ["Eröffnung": { explainedOpening = note }]
    }

    private var rows: [(title: String, value: String)] {
        var rows = record.opponent.map { [("Gegner", "Computer"), ("Stärke", $0.strength)] } ?? [("Partie", "zu zweit")]
        if let online = record.online {
            rows = [("Gegner", online.opponentName + (online.opponentRating.map { ", Wertung \($0)" } ?? "")),
                    ("Partie", "über Lichess, \(online.isRated ? "gewertet" : "ungewertet")")]
        }
        if let nearby = record.nearby {
            rows = [("Partie", "an zwei iPhones")]
            if let name = nearby.partnerName { rows.insert(("Gegner", name), at: 0) }
        }
        rows += timeLeft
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
        if !record.isTwoPlayer { rows.append(("Deine Farbe", record.playerSide.title)) }
        let date = record.isInterrupted ? record.lastPlayedAt : record.startedAt
        rows.append((record.isImported ? "Vom Brett importiert" : record.isInterrupted ? "Zuletzt gespielt" : "Gespielt am",
                     date.formatted(.dateTime.day().month(.wide).year())))
        return rows
    }

    /// Entscheidet mit, ob man jetzt weiterspielen will. Online läuft die Uhr bei Lichess weiter, der Stand hier wäre falsch.
    private var timeLeft: [(title: String, value: String)] {
        guard record.isInterrupted, record.online == nil, let clock = record.clock, clock.control != nil else { return [] }
        return [record.playerSide, record.playerSide.opposite].map { side in
            ("Restzeit \(record.name(of: side))", clock.text(for: clock.reading(side, now: .now)))
        }
    }
}

struct ShareGameButton: View {
    var record: GameRecord
    @Environment(AppModel.self) private var model

    var body: some View {
        if let url = model.lichessURL(of: record) {
            Link("Lichess", destination: url)
        } else if let pgn = try? record.pgn(playerName: model.lichess.name ?? "Ich") {
            ShareLink(item: pgn).accessibilityLabel("Partie teilen")
        }
    }
}
