import BoardLink
import Foundation
import Observation

/// Holt die Partien aus dem Speicher des Bretts. Das Brett gibt immer nur die neueste her,
/// deshalb wird jede nach dem Speichern dort gelöscht, und zwar erst dann.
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
    /// Neueste zuerst.
    public private(set) var games: [GameRecord] = []
    /// Aufzeichnungen, in denen keine Partie zu erkennen war.
    public private(set) var unreadable = 0

    public var isRunning: Bool { if case .running = state { true } else { false } }

    private let hub: BoardHub
    private let save: @MainActor (BoardRecording, [GameRecord]) async throws -> Bool

    /// `save` kehrt erst zurück, wenn alles sicher auf dem Gerät liegt, und mit `false`, wenn die Aufzeichnung schon da war.
    public init(hub: BoardHub, save: @escaping @MainActor (BoardRecording, [GameRecord]) async throws -> Bool) {
        self.hub = hub
        self.save = save
    }

    public func run() async {
        guard !isRunning else { return }
        let total = hub.storedGames
        games = []
        unreadable = 0
        state = .running(game: 1, of: max(total, 1))
        do throws(BoardStorageError) {
            var previous: BoardRecording?
            var count = 0
            // Das Brett kennt keine Uhrzeit. Eine Sekunde Abstand hält wenigstens die Reihenfolge fest.
            var date = Date()
            while let recording = try await hub.readNewestGame() {
                guard recording != previous else { throw .notDeleted }
                count += 1
                state = .running(game: count, of: max(total, count))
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
                try await hub.deleteNewestGame()
                previous = recording
            }
            state = .done
        } catch {
            state = .failed(.board(error))
        }
    }
}
