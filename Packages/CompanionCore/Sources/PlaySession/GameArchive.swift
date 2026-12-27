import Foundation

/// Legt jede Partie als eigene JSON-Datei ab. Eine beschädigte Datei betrifft so nur diese eine Partie.
public actor GameArchive {
    private let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func save(_ record: GameRecord) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: url(record.id), options: .atomic)
    }

    public struct Contents: Sendable {
        /// Neueste zuerst.
        public var games: [GameRecord] = []
        /// Bleiben liegen, damit eine spätere Fassung sie vielleicht wieder lesen kann.
        public var unreadable: [(file: URL, error: any Error)] = []
    }

    public func load() -> Contents {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var contents = Contents()
        for file in files where file.pathExtension == "json" {
            do { try contents.games.append(decoder.decode(GameRecord.self, from: Data(contentsOf: file))) } catch { contents.unreadable.append((file, error)) }
        }
        contents.games.sort { $0.startedAt > $1.startedAt }
        return contents
    }

    public func delete(_ id: UUID) throws {
        guard FileManager.default.fileExists(atPath: url(id).path) else { return }
        try FileManager.default.removeItem(at: url(id))
    }

    private func url(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
}
