import XCTest

/// Partie am Brett, während die App nicht zu sehen ist.
@MainActor
final class BackgroundTests: UITestCase {
    private let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Der Zug kommt vom Brett, der Computer antwortet, und die Live-Aktivität sagt, was nachzuziehen ist.
    /// Auf einem frisch gestarteten Simulator zeigt iOS die erste Live-Aktivität manchmal nie an, obwohl das System sie samt Inhalt hat.
    /// Eine neue Partie bringt eine neue.
    func testGameGoesOnInTheBackground() {
        let app = XCUIApplication()
        let task = system.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'die Felder leuchten'")).firstMatch
        for _ in 1...3 where !task.exists {
            XCUIDevice.shared.press(.home)
            startGameAndLeave()
            openNotificationCenter()
            _ = task.waitForExistence(timeout: 40)
        }
        XCTAssertTrue(task.exists, system.debugDescription)
        sleep(1)
        shoot("150-live-aktivitaet")
        app.activate()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 10))
        shoot("151-zurueck-in-der-partie")
    }

    private func startGameAndLeave() {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        let limit = button(app, "Bedenkzeit")
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        limit.tap()
        app.buttons["10 Min. + 5 Sek. je Zug"].tap()
        XCTAssertTrue(button(app, "Bedenkzeit, 10 Min. + 5 Sek.").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
    }

    /// Sie sieht aus wie der Sperrbildschirm.
    private func openNotificationCenter() {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.001))
            .press(forDuration: 0.1, thenDragTo: system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    }
}
