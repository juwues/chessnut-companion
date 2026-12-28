import ChessComKit
import Foundation
import LichessKit
import Observation

/// Eigene Partien bei einer Schachplattform zum Aussuchen. In die App kommt nur, was der Nutzer auswerten will.
@MainActor @Observable
public final class AccountGames: Identifiable {
    public enum Problem: Error, Equatable, Sendable {
        case offline, signedOut, rateLimited, failed
        /// Unter dem Namen gibt es dort kein Konto.
        case unknownName
    }

    /// Zuletzt gespielte zuerst. Was schon in der App liegt, steht hier mit deren Stand.
    public var games: [GameRecord] { found.map { known($0) ?? $0 } }
    public private(set) var isLoading = false
    public private(set) var problem: Problem?
    public private(set) var hasOlder = true

    private let history: any GameHistory
    private let library: GameLibrary
    private var found: [GameRecord] = []

    public init(_ history: any GameHistory, library: GameLibrary) {
        self.history = history
        self.library = library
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
                let page = try await history.next()
                hasOlder = page.hasOlder
                found += page.games.filter { game in !found.contains { $0.online?.id == game.online?.id } }
                if !page.games.isEmpty || !hasOlder { return }
            }
        } catch {
            problem = Problem(error)
        }
    }

    /// Legt die Partie in der App ab, falls sie dort noch fehlt.
    public func keep(_ game: GameRecord) {
        if known(game) == nil { library.add(game) }
    }

    /// Die Nummern der Plattformen sehen verschieden aus und kommen sich nicht in die Quere.
    private func known(_ game: GameRecord) -> GameRecord? { library.records.first { $0.online?.id == game.online?.id } }
}

extension AccountGames.Problem {
    /// `nil`, wenn niemand mehr auf die Antwort wartet.
    init?(_ error: any Error) {
        switch error {
        case LichessError.cancelled, ChessComError.cancelled: return nil
        case LichessError.offline, ChessComError.offline: self = .offline
        case LichessError.unauthorized: self = .signedOut
        case LichessError.rateLimited, ChessComError.rateLimited: self = .rateLimited
        case ChessComError.unknownPlayer: self = .unknownName
        default: self = .failed
        }
    }
}

/// Die beendeten Partien eines Kontos, seitenweise und zuletzt gespielte zuerst.
@MainActor
public protocol GameHistory: AnyObject {
    /// Eine Seite kann leer sein, obwohl es ältere Partien gibt. Nach einem Fehler kommt beim nächsten Mal dieselbe.
    func next() async throws -> (games: [GameRecord], hasOlder: Bool)
}

public final class LichessHistory: GameHistory {
    private let client: LichessClient
    private let userName: String
    private let pageSize: Int
    private var oldest: Date?

    public init(client: LichessClient, userName: String, pageSize: Int = 20) {
        self.client = client
        self.userName = userName
        self.pageSize = pageSize
    }

    public func next() async throws -> (games: [GameRecord], hasOlder: Bool) {
        let page = try await client.games(of: userName, before: oldest, count: pageSize)
        oldest = page.map(\.startedAt).min() ?? oldest
        return (await Self.records(page, user: userName), page.count >= pageSize)
    }

    /// Alle Züge nachzuspielen dauert zu lange für den Hauptthread.
    @concurrent private static func records(_ page: [LichessArchivedGame], user: String) async -> [GameRecord] {
        page.compactMap { GameRecord($0, user: user) }
    }
}

/// Chess.com liefert immer ganze Monate, das können Hunderte Partien sein. Gezeigt werden sie trotzdem seitenweise.
public final class ChessComHistory: GameHistory {
    private let client: ChessComClient
    private let userName: String
    private let pageSize: Int
    /// Noch nicht geladen, der neueste zuerst. `nil`, solange noch keine Antwort da ist.
    private var months: [ChessComMonth]?
    /// Geladen, aber noch nicht gezeigt.
    private var waiting: ArraySlice<ChessComGame> = []

    public init(client: ChessComClient, userName: String, pageSize: Int = 20) {
        self.client = client
        self.userName = userName
        self.pageSize = pageSize
    }

    public func next() async throws -> (games: [GameRecord], hasOlder: Bool) {
        var remaining = if let months { months } else { try await client.months(of: userName) }
        months = remaining
        // Am Monatsanfang stünde sonst fast nichts da. Wer selten spielt, soll aber nicht auf viele Monate warten.
        for _ in 0..<3 {
            guard waiting.count < pageSize, let month = remaining.first else { break }
            waiting += try await client.games(of: userName, in: month).filter(\.isUsable)
            remaining.removeFirst()
            months = remaining
        }
        let page = Array(waiting.prefix(pageSize))
        waiting = waiting.dropFirst(pageSize)
        return (await Self.records(page, user: userName), !waiting.isEmpty || !remaining.isEmpty)
    }

    /// Alle Züge nachzuspielen dauert zu lange für den Hauptthread.
    @concurrent private static func records(_ page: [ChessComGame], user: String) async -> [GameRecord] {
        page.compactMap { GameRecord($0, user: user) }
    }
}
