import Analysis
import PlaySession
import SwiftUI

/// Überschrift auf der Seite einer Partie: groß das Ergebnis, darunter der Gegner, dann leise, was dazu noch zu sagen ist.
struct GameTitle: View {
    var record: GameRecord
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.resultHeadline)
                .font(.title.bold())
                // Am Stück vorgelesen: „Verloren gegen den Computer“.
                .accessibilityLabel(record.resultTitle)
                .accessibilityAddTraits(.isHeader)
            if let pairing = record.pairingText { Text(pairing).accessibilityHidden(true) }
            if let detail { Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Technische Angaben zu einer Partie, am Ende ihrer Seite.
struct GameDetails: View {
    var record: GameRecord
    @Environment(AppModel.self) private var model
    @State private var explainedOpening: OpeningNote?

    var body: some View {
        DetailSection(title: "Partiedetails", rows: rows, explanations: openingExplanation)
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
                    ("Partie", "über \(online.platform.title), \(online.isRated ? "gewertet" : "ungewertet")")]
        }
        if let nearby = record.nearby {
            rows = [("Partie", "an zwei Geräten")]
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
        if record.isFromBoard { rows.append(("Begonnen", "ab einer Stellung vom Bluetooth-Schachbrett")) }
        if !record.isTwoPlayer { rows.append(("Deine Farbe", record.playerSide.title)) }
        rows.append((record.isImported ? "Vom Brett importiert" : record.isInterrupted ? "Zuletzt gespielt" : "Gespielt am",
                     record.shownDate.formatted(.dateTime.day().month(.wide).year())))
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

extension View {
    /// Teilen und „Mehr“ auf der Seite einer Partie.
    func gameMenu(for record: GameRecord, onClose: (() -> Void)? = nil) -> some View { modifier(GameMenu(record: record, onClose: onClose)) }
}

private struct GameMenu: ViewModifier {
    var record: GameRecord
    /// Statt „Zurück“, wenn unter der Seite nicht der Bildschirm davor liegt.
    var onClose: (() -> Void)?
    @Environment(AppModel.self) private var model
    @State private var isDeleted = false
    @State private var isSharing = false

    func body(content: Content) -> some View {
        content
            .shareSheet(for: record, isPresented: $isSharing)
            .toolbar {
                ShareToolbarItem(record: record, isSharing: $isSharing)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let webPage {
                            Link(destination: webPage.url) { Label("In \(webPage.platform.title) öffnen", systemImage: "arrow.up.right.square") }
                        }
                        // Sonst steht es im Fenster zum Teilen.
                        if !GameFilm.exists(for: record), webPage == nil, let pgn = try? record.pgn(playerName: model.lichess.name ?? "Ich") { PGNLink(pgn: pgn) }
                        Button("Partie löschen", systemImage: "trash", role: .destructive) {
                            isDeleted = true
                            model.path.removeAll { $0.reviewedGame == record.id }
                        }
                    } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("Mehr")
                        .tint(Color.ink)
                }
                if let onClose { CloseToolbarItem(action: onClose) }
            }
            // Erst wenn die Seite weg ist, sonst stünde sie beim Hinausgleiten leer da.
            .onDisappear { if isDeleted { model.trash(record.id) } }
    }

    private var webPage: (platform: ChessPlatform, url: URL)? { model.webPage(of: record) }
}
