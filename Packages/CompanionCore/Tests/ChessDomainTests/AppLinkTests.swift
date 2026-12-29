import Testing
@testable import ChessDomain

@Suite struct AppLinkTests {
    @Test func schemeComesFromTheAppItself() {
        let info: [String: Any] = ["CFBundleURLTypes": [["CFBundleURLName": "link", "CFBundleURLSchemes": ["io.github.juwues.Chess"]]]]
        #expect(AppLink.scheme(in: info) == "io.github.juwues.chess")
    }

    /// Lichess lehnt Schemata ohne Punkt ab.
    @Test func withoutAnAppTheDefaultApplies() {
        #expect(AppLink.scheme(in: nil) == "io.github.juwues.chessnutcompanion")
        #expect(AppLink.scheme(in: ["CFBundleURLTypes": [[String: Any]]()]).contains("."))
    }
}
