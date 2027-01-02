import BoardLink
import ChessDomain
import Foundation
import Observation

/// Geht mit dem Nutzer durch, ob ein Brett das tut, was die App erwartet. Für Modelle, die bisher nur nach Herstellerangaben eingebaut sind.
@MainActor @Observable
public final class BoardCheck: Identifiable {
    public enum Part: String, CaseIterable, Sendable {
        /// Erkennt das Brett die Grundstellung? Das sieht die App selbst.
        case pieces
        /// Leuchten genau die Felder, die leuchten sollen? Das sieht nur der Nutzer.
        case leds
        case tone
    }

    public let parts: [Part]
    public private(set) var results: [Part: Bool] = [:]
    /// Was gerade dran ist, `nil`, wenn alles beantwortet ist.
    public var current: Part? { parts.first { results[$0] == nil } }
    public var failed: [Part] { parts.filter { results[$0] == false } }

    /// Gedreht oder gespiegelt wären es andere Felder.
    public static let litSquares: Set<Square> = Set(["e2", "e4"].compactMap(Square.init))

    private let hub: BoardHub
    private let name: String
    /// Was das Brett gemeldet hat, als die Figuren nicht stimmten, in seinen eigenen Koordinaten.
    @ObservationIgnored private var misread: Placement?
    @ObservationIgnored private var watcher: Task<Void, Never>?

    /// Prüft das Brett, das gerade verbunden ist.
    public init(hub: BoardHub) {
        self.hub = hub
        name = hub.boardName ?? ""
        parts = Part.allCases.filter { $0 != .tone || hub.model?.hasTones != false }
    }

    public func start() {
        watcher?.cancel()
        watcher = Task { [weak self, hub] in
            for await (isConnected, placement) in Observations({ (hub.state.isConnected, hub.placement) }) {
                guard !Task.isCancelled, let self else { return }
                guard isConnected else { continue }
                if self.current == .pieces, let placement, placement == .start || placement.rotated == .start {
                    self.answer(true)
                } else if self.current == .leds, !hub.isTesting {
                    // Nach einem Abbruch ist das Brett dunkel.
                    self.show()
                }
            }
        }
    }

    public func stop() {
        watcher?.cancel()
        hub.showInCheck(nil)
    }

    /// Stimmt der Teil, der gerade dran ist? Danach kommt der nächste.
    public func answer(_ fits: Bool) {
        guard let current else { return }
        if current == .pieces, !fits { misread = hub.placement }
        results[current] = fits
        show()
    }

    public func repeatTone() { if current == .tone { hub.soundInCheck() } }

    private func show() {
        switch current {
        case .leds: hub.showInCheck(Self.litSquares)
        case .tone:
            hub.showInCheck(nil)
            hub.soundInCheck()
        case .pieces, nil: hub.showInCheck(nil)
        }
    }

    /// Zum Teilen, mit nichts als dem, was für die Suche nach dem Fehler nötig ist. `system` nennt App und iOS.
    public func report(system: String) -> String {
        var lines = ["Brett: \(name)"]
        for part in parts {
            let (title, good, bad) = switch part {
            case .pieces: ("Figuren", "erkannt", "nicht richtig erkannt")
            case .leds: ("LEDs", "richtig", "falsch oder dunkel")
            case .tone: ("Ton", "zu hören", "nicht zu hören")
            }
            lines.append("\(title): " + (results[part].map { $0 ? good : bad } ?? "nicht geprüft"))
            if part == .pieces, results[part] == false { lines.append("Das Brett meldet: \(misread?.fen ?? "nichts")") }
        }
        return (lines + [system]).joined(separator: "\n")
    }
}
