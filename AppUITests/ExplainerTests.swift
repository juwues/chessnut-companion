import XCTest

/// Karten, die beim ersten Mal etwas erklären. Alle anderen Tests laufen ohne sie.
final class ExplainerTests: UITestCase {
    private func card(_ app: XCUIApplication, _ title: String) -> XCUIElement { app.staticTexts[title] }

    private func close(_ app: XCUIApplication, _ title: String, with button: String = "Verstanden") {
        app.buttons[button].tap()
        XCTAssertTrue(card(app, title).waitForNonExistence(timeout: 5))
    }

    private func leaveGame(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// Am Brett kommt erst die Karte zum Brett, die zur Uhr mit der nächsten Partie und keine ein zweites Mal.
    func testCardsForBoardAndClock() throws {
        let board = "So spielst du am Brett", clock = "Dein Gerät ist auch Schachuhr"
        let app = launch("-erklaeren")
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 20))
        connectBoard(app)
        button(app, "Neue Partie").tap()
        let limit = button(app, "Bedenkzeit")
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        limit.tap()
        app.buttons["10 Min. + 5 Sek. je Zug"].tap()
        button(app, "Partie starten").tap()
        XCTAssertTrue(card(app, board).waitForExistence(timeout: 10))
        sleep(1)
        shoot("90-karte-brett")
        // Alles passt ohne Rollen auf das kleinste iPhone.
        let last = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Sperrbildschirm'")).firstMatch
        XCTAssertLessThan(last.frame.maxY, app.buttons["Verstanden"].frame.minY)
        // Dahinter ist nichts antippbar. XCUITest hält die Kopfleiste trotzdem für erreichbar, deshalb wirklich tippen.
        app.buttons["Mehr"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["Große Schachuhr"].waitForExistence(timeout: 2))
        XCTAssertTrue(card(app, board).exists)
        close(app, board)
        // Je Partie nur eine.
        XCTAssertFalse(card(app, clock).waitForExistence(timeout: 3))

        leaveGame(app)
        button(app, "Neue Partie").tap()
        button(app, "Partie starten").tap()
        XCTAssertTrue(card(app, clock).waitForExistence(timeout: 10))
        XCTAssertFalse(card(app, board).exists)
        sleep(1)
        shoot("91-karte-uhr")
        // Drehen ist die Antwort auf die Karte.
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["uhr-status"].waitForExistence(timeout: 20))
        XCTAssertFalse(card(app, clock).exists)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(button(app, "Mehr").waitForExistence(timeout: 20))
        XCTAssertFalse(card(app, clock).waitForExistence(timeout: 3))
    }

    func testCardForAnalysis() throws {
        let title = "So liest du die Analyse"
        let app = launch("-erklaeren", "-hell")
        openReview(app)
        openFullAnalysis(app)
        XCTAssertTrue(card(app, title).waitForExistence(timeout: 10))
        sleep(1)
        shoot("92-karte-analyse")
        close(app, title, with: "Schließen")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openFullAnalysis(app)
        XCTAssertTrue(app.buttons["Nächster Zug"].waitForExistence(timeout: 5))
        XCTAssertFalse(card(app, title).waitForExistence(timeout: 3))
    }

    /// Bei sehr großer Schrift rollt der Inhalt, die Knöpfe bleiben stehen.
    func testCardWithLargeType() throws {
        let app = launch("-erklaeren", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        openFullAnalysis(app)
        XCTAssertTrue(app.buttons["Verstanden"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("93-karte-grosse-schrift")
        XCTAssertTrue(app.buttons["Verstanden"].isHittable)
        XCTAssertTrue(app.buttons["Schließen"].isHittable)
    }
}
