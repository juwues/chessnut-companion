import ChessDomain
import EngineKit
import Foundation
import Observation

/// Womit der Coach an ein Sprachmodell kommt.
public enum CoachAccess: Sendable, CaseIterable {
    /// Über unsere Funktion, ohne eigenes Konto.
    case invitation
    /// Mit dem eigenen API-Schlüssel des Nutzers.
    case claude
}

/// Ablage für Code und Schlüssel, auf dem iPhone die Keychain.
public protocol CoachSecretStore: Sendable {
    func secret(for access: CoachAccess) -> String?
    /// `nil` löscht den Eintrag.
    func setSecret(_ secret: String?, for access: CoachAccess) throws
}

/// Der eine verbundene Zugang. Wer verbindet, hat vorher zugestimmt, dass Stellungen an die KI gehen;
/// ohne Zugang gibt es keinen Coach mit Modell und damit keine Anfrage.
@MainActor @Observable
public final class CoachAccount {
    public private(set) var access: CoachAccess?
    public private(set) var isConnecting = false
    /// Einladungscodes gibt es nur in Builds, die die Adresse der Funktion kennen.
    public var offersInvitation: Bool { url != nil }

    private let url: URL?
    private let store: any CoachSecretStore
    private let http: any HTTPClient

    /// `host`: Rechnername der Funktion hinter dem Einladungscode.
    public init(host: String?, store: any CoachSecretStore, http: any HTTPClient) {
        url = host.flatMap { $0.isEmpty ? nil : URL(string: "https://\($0)") }
        self.store = store
        self.http = http
        access = CoachAccess.allCases.first { model(for: $0, secret: { store.secret(for: $0) })?.hasAccess == true }
    }

    /// Prüft einen Einladungscode, bevor er gespeichert wird. Wirft `CoachError` oder den Fehler der Ablage.
    public func connect(_ access: CoachAccess, secret: String) async throws {
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isConnecting, !secret.isEmpty else { return }
        isConnecting = true
        defer { isConnecting = false }
        if let invitation = model(for: access, secret: { _ in secret }) as? InvitationAPI { try await invitation.checkCode() }
        try store.setSecret(secret, for: access)
        for other in CoachAccess.allCases where other != access { try store.setSecret(nil, for: other) }
        self.access = access
    }

    public func disconnect() throws {
        for access in CoachAccess.allCases { try store.setSecret(nil, for: access) }
        access = nil
    }

    /// `nil` ohne Zugang. Tipps, Live-Coach und Auswertung gibt es dann trotzdem, mit Texten aus `LocalCoach`.
    public func coach(analyzer: any PositionAnalyzer) -> (any ChessCoach & ConversationWriter)? {
        guard let access, let model = model(for: access, secret: { [store] in store.secret(for: $0) }) else { return nil }
        return ModelCoach(model: model, analyzer: analyzer)
    }

    /// Code und Schlüssel werden je Anfrage gelesen, damit Trennen auch laufende Partien erreicht.
    private func model(for access: CoachAccess, secret: @escaping @Sendable (CoachAccess) -> String?) -> (any LanguageModel)? {
        switch access {
        case .invitation: url.map { InvitationAPI(url: $0, code: { secret(.invitation) }, http: http) }
        case .claude: ClaudeAPI(apiKey: { secret(.claude) }, http: http)
        }
    }
}
