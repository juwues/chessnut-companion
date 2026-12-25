import BoardLink
import ChessDomain
import Foundation

/// Rohdaten vom Brett. Dort sind sie nach dem Import gelöscht, und die Zugerkennung ist nicht unfehlbar.
/// Bleibt liegen, bis alle Partien daraus gelöscht sind.
public actor RecordingArchive {
    private struct File: Codable {
        var importedAt: Date
        var games: Set<UUID>
        var placements: [String]
    }

    private let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func save(_ recording: BoardRecording, games: [UUID], importedAt: Date) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = File(importedAt: importedAt, games: Set(games), placements: recording.placements.map(\.fen))
        try JSONEncoder().encode(file).write(to: directory.appendingPathComponent("\(UUID().uuidString).json"), options: .atomic)
    }

    /// Dieselbe Aufzeichnung kommt noch einmal, wenn die Verbindung zwischen Speichern und Löschen abriss.
    public func contains(_ recording: BoardRecording) -> Bool {
        let placements = recording.placements.map(\.fen)
        return files().contains { $0.file.placements == placements }
    }

    public func forget(game: UUID) {
        for (url, var file) in files() where file.games.remove(game) != nil {
            if file.games.isEmpty { try? FileManager.default.removeItem(at: url) } else { try? JSONEncoder().encode(file).write(to: url, options: .atomic) }
        }
    }

    private func files() -> [(url: URL, file: File)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }
            .compactMap { url in (try? JSONDecoder().decode(File.self, from: Data(contentsOf: url))).map { (url, $0) } }
    }
}
