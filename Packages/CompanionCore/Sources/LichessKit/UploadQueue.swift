import Foundation

public struct LichessUploadResult: Sendable {
    public let gameID: UUID
    public let result: Result<LichessImport, LichessError>
}

/// Vorgemerkte Uploads, dauerhaft gespeichert. Pro Datei nur eine Instanz verwenden.
public actor UploadQueue {
    private struct Item: Codable {
        var gameID: UUID
        var pgn: String
        /// Lichess-Name bei der Vormerkung. Fehlt bei Vormerkungen aus älteren Fassungen, dann gilt das nächste Konto.
        var account: String?
    }

    private struct Contents: Codable {
        var pending: [Item] = []
        var done: Set<UUID> = []
        var pausedUntil: Date?
    }

    private let fileURL: URL
    private let now: @Sendable () -> Date
    private var contents: Contents
    private var isProcessing = false

    public init(fileURL: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.fileURL = fileURL
        self.now = now
        let data = try? Data(contentsOf: fileURL)
        contents = data.flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    public var pendingGameIDs: [UUID] { contents.pending.map(\.gameID) }

    /// `false`, wenn die Partie schon vorgemerkt oder importiert ist.
    @discardableResult
    public func enqueue(gameID: UUID, pgn: String, account: String) throws -> Bool {
        guard !contents.done.contains(gameID), !pendingGameIDs.contains(gameID) else { return false }
        contents.pending.append(Item(gameID: gameID, pgn: pgn, account: account))
        try save()
        return true
    }

    /// Für gelöschte Partien. Was gerade unterwegs ist, kommt noch an.
    public func remove(gameID: UUID) throws {
        guard pendingGameIDs.contains(gameID) else { return }
        contents.pending.removeAll { $0.gameID == gameID }
        try save()
    }

    /// `account`: Lichess-Name zu `client`. Vormerkungen anderer Konten warten, bis wieder jemand damit angemeldet ist.
    public func process(using client: LichessClient, account: String) async -> [LichessUploadResult] {
        guard !isProcessing else { return [] }
        isProcessing = true
        defer { isProcessing = false }

        var results: [LichessUploadResult] = []
        while let item = contents.pending.first(where: { $0.account == nil || $0.account == account }) {
            if let until = contents.pausedUntil, now() < until { break }
            do {
                let imported = try await client.importGame(pgn: item.pgn)
                finish(item.gameID, imported: true)
                results.append(LichessUploadResult(gameID: item.gameID, result: .success(imported)))
            } catch {
                let failure = error as? LichessError ?? .invalidResponse
                results.append(LichessUploadResult(gameID: item.gameID, result: .failure(failure)))
                switch failure {
                case .invalidResponse:
                    // Die Antwort war erfolgreich, nur unlesbar: nicht noch einmal importieren.
                    finish(item.gameID, imported: true)
                case .server(let status) where (400..<500).contains(status) && status != 408:
                    finish(item.gameID, imported: false)
                case .rateLimited:
                    contents.pausedUntil = now().addingTimeInterval(60)
                    try? save()
                    return results
                case .offline, .unauthorized, .cancelled, .server:
                    return results
                }
            }
        }
        return results
    }

    private func finish(_ gameID: UUID, imported: Bool) {
        contents.pending.removeAll { $0.gameID == gameID }
        if imported { contents.done.insert(gameID) }
        // Misslingt das Speichern, gilt der Stand im Speicher bis zum nächsten erfolgreichen Schreiben.
        try? save()
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(contents).write(to: fileURL, options: .atomic)
    }
}
