import Foundation
import LichessKit
import Observation

/// Eigene Partien bei Lichess zum Aussuchen. In die App kommt nur, was der Nutzer auswerten will.
@MainActor @Observable
public final class LichessGames: Identifiable {
    public enum Problem: Equatable, Sendable { case offline, signedOut, rateLimited, failed }

    /// Zuletzt begonnene zuerst. Was schon in der App liegt, steht hier mit deren Stand.
    public var games: [GameRecord] { found.map { known($0) ?? $0 } }
    public private(set) var isLoading = false
    public private(set) var problem: Problem?
    public private(set) var hasOlder = true

    private let client: LichessClient
    private let userName: String
    private let library: GameLibrary
    private let pageSize: Int
    private var found: [GameRecord] = []
    @ObservationIgnored private var oldest: Date?

    public init(client: LichessClient, userName: String, library: GameLibrary, pageSize: Int = 20) {
        self.client = client
        self.userName = userName
        self.library = library
        self.pageSize = pageSize
    }

    /// Lädt die neuesten Partien, danach mit jedem Aufruf ältere.
    public func load() async {
        guard !isLoading, hasOlder else { return }
        isLoading = true
        problem = nil
        defer { isLoading = false }
        do {
            // Wer viele Varianten spielt, bekäme sonst leere Seiten. Irgendwann ist trotzdem Schluss.
            for _ in 0..<5 {
                let page = try await client.games(of: userName, before: oldest, count: pageSize)
                let new = await Self.records(page, user: userName)
                oldest = page.map(\.startedAt).min() ?? oldest
                hasOlder = page.count >= pageSize
                found += new.filter { game in !found.contains { $0.online?.id == game.online?.id } }
                if !new.isEmpty || !hasOlder { return }
            }
        } catch {
            problem = switch error as? LichessError {
            case .cancelled: nil
            case .offline: .offline
            case .unauthorized: .signedOut
            case .rateLimited: .rateLimited
            default: .failed
            }
        }
    }

    /// Legt die Partie in der App ab, falls sie dort noch fehlt.
    public func keep(_ game: GameRecord) {
        if known(game) == nil { library.add(game) }
    }

    private func known(_ game: GameRecord) -> GameRecord? { library.records.first { $0.online?.id == game.online?.id } }

    /// Alle Züge nachzuspielen dauert zu lange für den Hauptthread.
    @concurrent private static func records(_ page: [LichessArchivedGame], user: String) async -> [GameRecord] {
        page.compactMap { GameRecord($0, user: user) }
    }
}
