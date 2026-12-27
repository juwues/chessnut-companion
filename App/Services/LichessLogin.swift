import AuthenticationServices
import LichessKit
import Synchronization
import UIKit

/// Lichess-Anmeldung im System-Anmeldefenster.
@MainActor
final class LichessLogin {
    private var session: ASWebAuthenticationSession?
    // Die Sitzung hält ihren Anker nur schwach.
    private var anchor: LoginAnchor?

    /// Führt die ganze Anmeldung aus und liefert das Token.
    func signIn(oauth: LichessOAuth = LichessOAuth()) async throws -> LichessToken {
        let callback = try await signIn(url: oauth.authorizationURL)
        return try await oauth.exchange(code: oauth.code(from: callback))
    }

    /// Zeigt die Anmeldeseite und liefert die Rücksprung-URL.
    func signIn(url: URL) async throws -> URL {
        guard session == nil, let window = Self.currentWindow() else { throw LichessError.cancelled }
        let anchor = LoginAnchor(window: window)
        self.anchor = anchor
        defer {
            session = nil
            self.anchor = nil
        }
        return try await withCheckedThrowingContinuation { continuation in
            // Startet das Fenster nicht, kann das System trotzdem noch zurückrufen.
            let answer = Answer(continuation)
            // @Sendable: Der Rückruf darf nicht an den MainActor gebunden sein.
            let completion: @Sendable (URL?, (any Error)?) -> Void = { callback, error in
                if let callback {
                    answer.give(.success(callback))
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    answer.give(.failure(LichessError.cancelled))
                } else {
                    answer.give(.failure(error ?? LichessError.invalidResponse))
                }
            }
            let session = ASWebAuthenticationSession(
                url: url, callback: .customScheme(LichessOAuth.callbackScheme), completionHandler: completion)
            session.presentationContextProvider = anchor
            self.session = session
            if !session.start() { answer.give(.failure(LichessError.invalidResponse)) }
        }
    }

    private static func currentWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? scene?.windows.first
    }
}

/// Gibt nur die erste Antwort weiter, eine zweite brächte die App zum Absturz.
private final class Answer: Sendable {
    private let continuation: Mutex<CheckedContinuation<URL, any Error>?>

    init(_ continuation: CheckedContinuation<URL, any Error>) { self.continuation = Mutex(continuation) }

    func give(_ result: Result<URL, any Error>) {
        let waiting = continuation.withLock { continuation in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}

/// Fenster, über dem die Anmeldeseite erscheint.
@MainActor
private final class LoginAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: UIWindow

    init(window: UIWindow) {
        self.window = window
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // Das System fragt immer auf dem Hauptthread.
        MainActor.assumeIsolated { window }
    }
}
