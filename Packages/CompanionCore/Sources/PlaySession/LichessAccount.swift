import ChessDomain
import Foundation
import LichessKit
import Observation

/// Eine gültige Anmeldung bei Lichess.
public struct LichessCredentials: Equatable, Sendable {
    public var name: String
    public var token: LichessToken
    public init(name: String, token: LichessToken) {
        self.name = name
        self.token = token
    }
}

/// Ablage der Anmeldung, damit sie den nächsten Start der App übersteht.
@MainActor
public protocol LichessCredentialStore {
    func load() -> LichessCredentials?
    /// `nil` löscht die Anmeldung.
    func save(_ credentials: LichessCredentials?) throws
}

/// Die Anmeldung bei Lichess und was unter ihr geschieht: beendete Partien ablegen und den Zugang für alles andere geben.
@MainActor @Observable
public final class LichessAccount {
    public enum Problem: Equatable, Sendable {
        case signInFailed
        /// Lichess erkennt die Anmeldung nicht mehr an.
        case rejected
        /// Eine Online-Partie soll weitergehen, aber niemand ist angemeldet.
        case neededToResume
    }

    /// Name bei Lichess, `nil` ohne Anmeldung.
    public var name: String? { credentials?.name }
    /// Angemeldet und mit der Erlaubnis, dort zu spielen.
    public var canPlay: Bool { credentials?.token.canPlay ?? false }
    /// Zugang mit der aktuellen Anmeldung. Zum Spielen braucht er zusätzlich `canPlay`.
    public var client: LichessClient? { credentials.map { client(for: $0.token) } }
    public private(set) var isSigningIn = false
    public private(set) var problem: Problem?

    /// Was noch mit der alten Anmeldung arbeitet, muss aufhören.
    @ObservationIgnored public var onSignOut: (() -> Void)?
    /// Für das Protokoll der App.
    @ObservationIgnored public var onFailure: ((String, any Error) -> Void)?

    private var credentials: LichessCredentials?
    private let store: any LichessCredentialStore
    private let http: any HTTPClient & HTTPLineClient
    private let uploads: UploadQueue
    private let library: GameLibrary

    public init(store: any LichessCredentialStore, http: any HTTPClient & HTTPLineClient, uploads: UploadQueue, library: GameLibrary) {
        self.store = store
        self.http = http
        self.uploads = uploads
        self.library = library
        credentials = store.load()
    }

    // MARK: - Anmeldung

    /// `show` zeigt die Anmeldeseite und liefert die Rücksprung-URL.
    public func signIn(show: (URL) async throws -> URL) async {
        guard !isSigningIn else { return }
        isSigningIn = true
        problem = nil
        defer { isSigningIn = false }
        do {
            let oauth = LichessOAuth(http: http)
            let token = try await oauth.exchange(code: oauth.code(from: show(oauth.authorizationURL)))
            let new = try await LichessCredentials(name: client(for: token).account().username, token: token)
            try store.save(new)
            let earlier = credentials
            credentials = new
            // Wer nur neu zugestimmt hat, braucht die alte Anmeldung nicht mehr.
            if let earlier { revoke(earlier.token) }
        } catch LichessError.cancelled {
        } catch {
            onFailure?("Bei Lichess anmelden", error)
            problem = .signInFailed
        }
    }

    public func signOut() {
        guard let old = credentials else { return }
        credentials = nil
        do { try store.save(nil) } catch { onFailure?("Lichess-Anmeldung löschen", error) }
        onSignOut?()
        revoke(old.token)
    }

    /// Lichess hat eine Anfrage mit der aktuellen Anmeldung abgewiesen.
    public func reject() {
        signOut()
        problem = .rejected
    }

    public func askToResume() { problem = .neededToResume }

    /// Misslingt das, läuft die Anmeldung bei Lichess von selbst ab.
    private func revoke(_ token: LichessToken) { Task { [http] in try? await LichessOAuth(http: http).revoke(token) } }

    private func client(for token: LichessToken) -> LichessClient {
        LichessClient(token: token.accessToken, http: http, streaming: http)
    }

    // MARK: - Partien ablegen

    /// Merkt eine beendete Partie vor und legt sie ab, sobald es geht. Andere Partien und solche, die schon dort oder bei Chess.com liegen, bleiben, wie sie sind.
    public func upload(_ record: GameRecord) {
        guard record.outcome != nil, record.webPage == nil, let name else { return }
        Task {
            do { try await uploads.enqueue(gameID: record.id, pgn: record.pgn(playerName: name), account: name) } catch {
                onFailure?("Partie für Lichess vormerken", error)
            }
            await process()
        }
    }

    /// Für gelöschte Partien.
    public func forget(_ game: UUID) {
        Task { do { try await uploads.remove(gameID: game) } catch { onFailure?("Vormerkung löschen", error) } }
    }

    /// Holt nach, was bisher nicht ging.
    public func retryUploads() { Task { await process() } }

    private func process() async {
        guard let used = credentials else { return }
        for upload in await uploads.process(using: client(for: used.token), account: used.name) {
            switch upload.result {
            case .success(let imported): library.update(upload.gameID) { $0.lichessURL = imported.url }
            case .failure(let error):
                onFailure?("Partie bei Lichess ablegen", error)
                // Inzwischen kann es eine neue Anmeldung geben, die weiter gilt.
                if error == .unauthorized, credentials == used { reject() }
            }
        }
    }
}
