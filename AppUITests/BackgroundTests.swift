import XCTest

/// Partie am Brett, während die App nicht zu sehen ist.
@MainActor
final class BackgroundTests: UITestCase {
    private let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Der Zug kommt vom Brett, der Computer antwortet, und die Live-Aktivität sagt, was nachzuziehen ist.
    func testGameGoesOnInTheBackground() throws {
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
        let task = system.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'die Felder leuchten'")).firstMatch
        // Kurz nach der Installation zeigt iOS auf langsamen Rechnern die erste Live-Aktivität manchmal nicht, obwohl das System sie schon hat.
        for _ in 1...4 where !task.exists {
            openNotificationCenter()
            if !task.waitForExistence(timeout: 20) { XCUIDevice.shared.press(.home) }
        }
        XCTAssertTrue(task.exists, system.debugDescription)
        sleep(1)
        shoot("150-live-aktivitaet")
        app.activate()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 10))
        shoot("151-zurueck-in-der-partie")
    }

    /// Sie sieht aus wie der Sperrbildschirm.
    private func openNotificationCenter() {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.001))
            .press(forDuration: 0.1, thenDragTo: system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    }
}
