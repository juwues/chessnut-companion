import ChessDomain
import Foundation

/// Hält Auswertungen bereit: die geöffnete und die, die gerade im Voraus entsteht. So geht eine Partie mit fertigem Fazit auf,
/// statt dass man ihr beim Rechnen zusieht. Gerechnet wird immer nur an einer.
@MainActor
public final class ReviewDesk {
    /// Dieselbe für alle ihre Bildschirme, bis eine andere Partie geöffnet wird.
    public private(set) var opened: ReviewSession?
    /// Läuft ohne eigenen Bildschirm. Wer die Partie öffnet, übernimmt sie mitten im Rechnen.
    private(set) var ahead: ReviewSession?
    /// Daran ist die Auswertung schon gescheitert. Sonst kämen die Partien dahinter nie an die Reihe.
    private var failed: Set<UUID> = []
    private let make: @MainActor (GameRecord) -> ReviewSession?

    /// `make` liefert `nil`, wenn sich die Partie nicht lesen lässt.
    public init(make: @escaping @MainActor (GameRecord) -> ReviewSession?) { self.make = make }

    public func open(_ record: GameRecord) -> ReviewSession? {
        if let opened, opened.record.id == record.id { return opened }
        opened?.cancel()
        if let ahead, ahead.record.id == record.id {
            opened = ahead
            self.ahead = nil
        } else {
            // Die gezeigte Partie bekommt die ganze Rechenzeit.
            pause()
            opened = make(record)
        }
        return opened
    }

    public func close() {
        opened?.cancel()
        opened = nil
    }

    /// Rechnet an der ersten dieser Partien. Ist sie fertig, geht es mit dem nächsten Aufruf weiter.
    public func workAhead(on waiting: [GameRecord]) {
        if let ahead, ahead.state == .failed { failed.insert(ahead.record.id) }
        for record in waiting where !failed.contains(record.id) {
            // Liegt schon unter dem Bildschirm der Partie bereit, wenn sie von ihrer Seite aus fortgesetzt wurde.
            if let opened, opened.record.id == record.id { return opened.startReview() }
            if ahead?.record.id == record.id { return }
            pause()
            ahead = make(record)
            if let ahead { return ahead.startReview() }
            failed.insert(record.id)
        }
    }

    /// Wenn etwas anderes die Rechenzeit braucht. Der nächste Aufruf von `workAhead(on:)` beginnt die Partie von vorn.
    public func pause() {
        ahead?.cancel()
        ahead = nil
    }

    public func forget(_ id: UUID) { if ahead?.record.id == id { pause() } }
}
