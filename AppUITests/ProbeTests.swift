import XCTest

/// Vorübergehend für Issue #152.
final class ProbeTests: UITestCase {
    func testA() throws { try tapNudge() }
    func testB() throws { try tapNudge("-ohne-ring") }
    func testC() throws { try tapNudge("-ohne-vibration") }

    private func tapNudge(_ extra: String...) throws {
        let app = launch(["-hell", "-sonde", "-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4"] + extra)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Weiterspielen'")).firstMatch.waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 40))
        shoot("probe")
        nudge.tap()
        XCTAssertTrue(button(app, "Was wäre besser?").waitForExistence(timeout: 5), "TIPP VERLOREN")
    }
}
