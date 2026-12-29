import BoardLink
import ChessDomain
import Foundation
import Observation

/// Eine Änderung an einer Partie. Sie nennt nur, was sich ändert: Partie, Auswertung und Upload arbeiten gleichzeitig
/// an derselben Partie und würden sich mit ganzen Ständen gegenseitig überschreiben.
@MainActor
public struct GameChange {
    /// Stand bei dem, der die Änderung meldet. Zählt nur, solange die Bibliothek die Partie noch nicht kennt.
    public let record: GameRecord
    let edit: (inout GameRecord) -> Void

    /// Ändert den eigenen Stand und liefert die passende Meldung.
    static func applying(to record: inout GameRecord, _ edit: @escaping (inout GameRecord) -> Void) -> GameChange {
        edit(&record)
        return GameChange(record: record, edit: edit)
    }
}

/// Besitzt alle Partien. Nur hier werden sie geändert, gespeichert und gelöscht.
@MainActor @Observable
public final class GameLibrary {
    /// Neu angelegte zuerst.
    public private(set) var records: [GameRecord] = []
    /// Gelöscht und nirgends mehr zu sehen, aber noch zurückzuholen. Ihre Datei liegt bis dahin noch da.
    public private(set) var trashed: GameRecord?
    /// So viele gespeicherte Partien lassen sich nicht lesen. Ihre Dateien bleiben liegen.
    public private(set) var unreadable = 0
    /// Eine Partie ließ sich nicht speichern. Kommt erst wieder, wenn dazwischen alles gespeichert war.
    public var isSavingProblemShown = false

    /// Nach jeder Änderung und für jede neue Partie, nicht beim Laden.
    @ObservationIgnored public var onChange: ((GameRecord) -> Void)?
    /// Eine Partie ist endgültig weg.
    @ObservationIgnored public var onDelete: ((UUID) -> Void)?
    /// Für das Protokoll der App.
    @ObservationIgnored public var onFailure: ((String, any Error) -> Void)?

    private let archive: GameArchive
    private let recordings: RecordingArchive
    /// Was noch auf die Platte muss. Geschrieben wird immer der neueste Stand, deshalb genügt die Kennung.
    @ObservationIgnored private var unsaved: [UUID] = []
    /// Eine Auswertung kann noch laufen, wenn ihre Partie gelöscht wird, und legte sie sonst wieder an.
    @ObservationIgnored private var deleted: Set<UUID> = []
    /// Dort stand `trashed`.
    @ObservationIgnored private var trashedIndex = 0
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var isFailing = false

    public init(archive: GameArchive, recordings: RecordingArchive) {
        self.archive = archive
        self.recordings = recordings
    }

    public subscript(id: UUID) -> GameRecord? { records.first { $0.id == id } }

    public func load() async {
        let stored = await archive.load()
        records += stored.games.filter { self[$0.id] == nil && !deleted.contains($0.id) }
        unreadable = stored.unreadable.count
        for (file, error) in stored.unreadable { onFailure?("Partie \(file.lastPathComponent) lesen", error) }
    }

    // MARK: - Ändern

    /// Legt die Partie an, falls es sie hier noch nicht gibt.
    public func apply(_ change: GameChange) {
        if self[change.record.id] == nil, trashed?.id != change.record.id { add(change.record) } else { update(change.record.id, change.edit) }
    }

    /// Eine Partie, die es nicht mehr gibt, bleibt gelöscht.
    public func update(_ id: UUID, _ edit: (inout GameRecord) -> Void) {
        if var game = trashed, game.id == id {
            // Auswertung oder Upload liefen noch. Holt der Nutzer die Partie zurück, soll nichts davon fehlen.
            edit(&game)
            trashed = game
            return write(id)
        }
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        edit(&records[index])
        write(id)
        onChange?(records[index])
    }

    public func add(_ record: GameRecord) {
        guard self[record.id] == nil, !deleted.contains(record.id) else { return }
        records.insert(record, at: 0)
        write(record.id)
        onChange?(record)
    }

    /// Endgültig, ohne Weg zurück.
    public func delete(_ id: UUID) {
        deleted.insert(id)
        records.removeAll { $0.id == id }
        write(id)
        onDelete?(id)
    }

    /// Löscht auf Widerruf, bis zu `emptyTrash()`. Zurückholen lässt sich immer nur die letzte.
    public func trash(_ id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        emptyTrash()
        trashedIndex = index
        trashed = records.remove(at: index)
    }

    public func restore() {
        guard let game = trashed else { return }
        // Inzwischen noch einmal von Lichess oder Chess.com geholt: Dann läge sie doppelt da.
        if let online = game.online, records.contains(where: { $0.online?.id == online.id }) { return emptyTrash() }
        trashed = nil
        records.insert(game, at: min(trashedIndex, records.count))
    }

    public func emptyTrash() {
        guard let id = trashed?.id else { return }
        trashed = nil
        delete(id)
    }

    /// Kehrt erst zurück, wenn alles auf dem Gerät liegt. `false`: Diese Aufzeichnung war schon da.
    public func add(_ games: [GameRecord], from recording: BoardRecording) async throws -> Bool {
        if await recordings.contains(recording) { return false }
        do {
            for game in games { try await archive.save(game) }
            // Zuletzt, damit ein Abbruch eher eine Partie doppelt lädt als eine verliert.
            try await recordings.save(recording, games: games.map(\.id), importedAt: Date())
        } catch {
            onFailure?("Partien vom Brett speichern", error)
            throw error
        }
        records.insert(contentsOf: games.reversed().filter { self[$0.id] == nil }, at: 0)
        games.forEach { onChange?($0) }
        return true
    }

    // MARK: - Speichern

    /// Versucht noch einmal, was sich bisher nicht speichern ließ.
    public func retry() { startWriting() }

    /// Wartet, bis alles geschrieben oder daran gescheitert ist.
    func settle() async { await writer?.value }

    private func write(_ id: UUID) {
        if !unsaved.contains(id) { unsaved.append(id) }
        startWriting()
    }

    private func startWriting() {
        guard writer == nil, !unsaved.isEmpty else { return }
        writer = Task {
            var failed: Set<UUID> = []
            while let id = unsaved.first(where: { !failed.contains($0) }) {
                // Vor dem Schreiben, damit eine Änderung währenddessen wieder vorgemerkt wird.
                unsaved.removeAll { $0 == id }
                do { try await store(id) } catch {
                    failed.insert(id)
                    if !unsaved.contains(id) { unsaved.append(id) }
                }
            }
            writer = nil
            isFailing = !failed.isEmpty
        }
    }

    private func store(_ id: UUID) async throws {
        guard let record = self[id] ?? trashed.flatMap({ $0.id == id ? $0 : nil }) else {
            do { try await archive.delete(id) } catch {
                onFailure?("Partie löschen", error)
                throw error
            }
            return await recordings.forget(game: id)
        }
        do { try await archive.save(record) } catch {
            onFailure?("Partie speichern", error)
            // Sonst stünde die Meldung nach jedem Zug wieder da.
            if !isFailing { isSavingProblemShown = true }
            isFailing = true
            throw error
        }
    }
}
