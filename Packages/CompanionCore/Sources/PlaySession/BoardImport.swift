import BoardLink
import Foundation
import Observation

/// Holt die Partien aus dem Speicher des Bretts. Das Brett gibt immer nur die neueste her. An ältere kommt man nur,
/// wenn die jüngeren dort gelöscht werden, und das geschieht erst, wenn sie gespeichert sind.
@MainActor @Observable
public final class BoardImport: Identifiable {
    public enum Problem: Hashable, Sendable { case board(BoardStorageError), saving }
    public enum State: Hashable, Sendable {
        case idle
        case running(game: Int, of: Int)
        case done
        case failed(Problem)
    }

    public private(set) var state: State = .idle
    /// Alles, was seit dem Anlegen geladen wurde, neueste zuerst.
    public private(set) var games: [GameRecord] = []
    /// Aufzeichnungen, in denen keine Partie zu erkennen war.
    public private(set) var unreadable = 0
    /// Ältere Partien, die noch auf dem Brett liegen.
    public private(set) var older = 0

    public var isRunning: Bool { if case .running = state { true } else { false } }

    private let hub: BoardHub
    /// Das Brett kennt keine Uhrzeit. Eine Sekunde Abstand hält wenigstens die Reihenfolge fest.
    private var date = Date()
    private let save: @MainActor (BoardRecording, [GameRecord]) async throws -> Bool

    /// `save` kehrt erst zurück, wenn alles sicher auf dem Gerät liegt, und mit `false`, wenn die Aufzeichnung schon da war.
    public init(hub: BoardHub, save: @escaping @MainActor (BoardRecording, [GameRecord]) async throws -> Bool) {
        self.hub = hub
        self.save = save
    }

    /// Ohne `includingOlder` kommt nur die neueste Partie, und auf dem Brett ändert sich nichts.
    /// Mit bleibt dort die älteste liegen, weil für sie nichts Platz machen muss.
    public func run(includingOlder: Bool) async {
        guard !isRunning else { return }
        var stored = max(hub.storedGames, 1)
        let total = includingOlder ? stored : 1
        older = 0
        state = .running(game: 1, of: total)
        do throws(BoardStorageError) {
            var previous: BoardRecording?
            var count = 0
            while let recording = try await hub.readNewestGame() {
                guard recording != previous else { throw .notDeleted }
                count += 1
                state = .running(game: count, of: total)
                let found = await Task.detached(priority: .userInitiated) { recording.games() }.value
                let records = found.reversed().map { game in
                    defer { date -= 1 }
                    return GameRecord(game, importedAt: date)
                }
                guard let isNew = try? await save(recording, records) else {
                    state = .failed(.saving)
                    return
                }
                if isNew {
                    games += records
                    if records.isEmpty { unreadable += 1 }
                }
                guard includingOlder, stored > 1 else {
                    hub.keptGames = stored
                    older = stored - 1
                    break
                }
                try await hub.deleteNewestGame()
                stored -= 1
                previous = recording
            }
            state = .done
        } catch {
            state = .failed(.board(error))
        }
    }
}
