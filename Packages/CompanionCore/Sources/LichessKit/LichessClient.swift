import ChessDomain
import Foundation

public struct LichessClient: Sendable {
    private let token: String
    private let http: any HTTPClient

    public init(token: String, http: any HTTPClient = URLSessionHTTPClient()) {
        self.token = token
        self.http = http
    }

    public func account() async throws -> LichessAccount {
        let request = try LichessHTTP.request("api/account", token: token)
        return try LichessHTTP.decode(LichessAccount.self, from: await LichessHTTP.send(request, with: http))
    }

    public func importGame(pgn: String) async throws -> LichessImport {
        let request = try LichessHTTP.request("api/import", method: "POST", token: token, form: [("pgn", pgn)])
        return try LichessHTTP.decode(LichessImport.self, from: await LichessHTTP.send(request, with: http))
    }
}
