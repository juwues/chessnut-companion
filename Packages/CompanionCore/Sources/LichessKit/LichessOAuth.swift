import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Ein Anmeldevorgang mit PKCE. Für jede Anmeldung eine neue Instanz anlegen.
public struct LichessOAuth: Sendable {
    /// Lichess verlangt keine Registrierung und zeigt den Namen beim Zustimmen an.
    public static let clientID = AppLink.scheme
    /// Lichess lehnt eigene Schemata ohne Punkt ab, deshalb die umgekehrte Domain.
    public static let callbackScheme = AppLink.scheme
    public static let redirectURI = "\(AppLink.scheme)://lichess"
    /// Einzige Berechtigung. Zum Speichern von Partien reicht die Anmeldung allein.
    public static let playScope = "board:play"

    let verifier: String
    let state: String
    private let http: any HTTPClient
    private let now: @Sendable () -> Date

    public init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.init(http: http, verifier: Self.randomString(), state: Self.randomString())
    }

    init(http: any HTTPClient, verifier: String, state: String, now: @escaping @Sendable () -> Date = { Date() }) {
        self.http = http
        self.verifier = verifier
        self.state = state
        self.now = now
    }

    private static func base64URL(_ bytes: some Sequence<UInt8>) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomString() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    public var authorizationURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lichess.org"
        components.path = "/oauth"
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: Self.base64URL(SHA256.hash(data: Data(verifier.utf8)))),
            URLQueryItem(name: "scope", value: Self.playScope),
            URLQueryItem(name: "state", value: state),
        ]
        // Aus festen Bestandteilen und gültigem Pfad entsteht immer eine URL.
        return components.url ?? URL(fileURLWithPath: "/")
    }

    public func code(from callback: URL) throws -> String {
        guard callback.scheme == Self.callbackScheme, callback.host == "lichess",
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems
        else { throw LichessError.invalidResponse }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw LichessError.invalidResponse }
        if let error = value("error") {
            throw error == "access_denied" ? LichessError.cancelled : .invalidResponse
        }
        guard let code = value("code"), !code.isEmpty else { throw LichessError.invalidResponse }
        return code
    }

    public func exchange(code: String) async throws -> LichessToken {
        struct Response: Decodable {
            var access_token: String
            var expires_in: Double
        }
        let request = try LichessHTTP.request("api/token", method: "POST", form: [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("code_verifier", verifier),
            ("redirect_uri", Self.redirectURI),
            ("client_id", Self.clientID),
        ])
        let response = try LichessHTTP.decode(Response.self, from: await LichessHTTP.send(request, with: http))
        return LichessToken(accessToken: response.access_token, expiresAt: now().addingTimeInterval(response.expires_in), scopes: [Self.playScope])
    }

    public func revoke(_ token: LichessToken) async throws {
        let request = try LichessHTTP.request("api/token", method: "DELETE", token: token.accessToken)
        _ = try await LichessHTTP.send(request, with: http)
    }
}
