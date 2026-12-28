import ChessComKit
import ChessDomain
import Foundation
import Observation

/// Der eigene Name bei Chess.com. Beendete Partien sind dort öffentlich, deshalb gibt es weder Anmeldung noch Passwort.
@MainActor @Observable
public final class ChessComAccount {
    public private(set) var name: String?
    public private(set) var isChecking = false
    public private(set) var problem: AccountGames.Problem?

    /// Hebt den Namen für den nächsten Start auf, `nil` vergisst ihn.
    @ObservationIgnored public var onChange: ((String?) -> Void)?

    public let client: ChessComClient

    public init(name: String?, http: any HTTPClient) {
        self.name = name
        client = ChessComClient(http: http)
    }

    /// Merkt sich den Namen, wenn es das Konto gibt.
    public func connect(_ typed: String) async {
        guard !isChecking else { return }
        isChecking = true
        problem = nil
        defer { isChecking = false }
        do { set(try await client.name(of: typed.trimmingCharacters(in: .whitespacesAndNewlines))) } catch { problem = AccountGames.Problem(error) }
    }

    public func disconnect() {
        problem = nil
        set(nil)
    }

    /// Das Konto gibt es nicht mehr, etwa nach einer Umbenennung.
    public func reject() {
        set(nil)
        problem = .unknownName
    }

    private func set(_ new: String?) {
        name = new
        onChange?(new)
    }
}
