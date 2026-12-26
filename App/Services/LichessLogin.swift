import AuthenticationServices
import LichessKit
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
            // @Sendable: Der Rückruf darf nicht an den MainActor gebunden sein.
            let completion: @Sendable (URL?, (any Error)?) -> Void = { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    continuation.resume(throwing: LichessError.cancelled)
                } else {
                    continuation.resume(throwing: LichessError.invalidResponse)
                }
            }
            let session = ASWebAuthenticationSession(
                url: url, callback: .customScheme(LichessOAuth.callbackScheme), completionHandler: completion)
            session.presentationContextProvider = anchor
            self.session = session
            if !session.start() { continuation.resume(throwing: LichessError.invalidResponse) }
        }
    }

    private static func currentWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? scene?.windows.first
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
