import XCTest

/// Nur für den UI-Audit: Wege, die noch kein Film zeigt. Wird nicht zusammengeführt.
@MainActor
final class AuditTests: UITestCase {
    /// Zieht vom linken Rand und lässt nach einem Teil des Weges los.
    private func edgeSwipe(_ app: XCUIApplication, to end: CGFloat, hold: TimeInterval = 0) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.55))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.55))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: hold > 0 ? 250 : 900, thenHoldForDuration: hold)
    }

    private func pullSheet(_ app: XCUIApplication, by distance: CGFloat, hold: TimeInterval) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.13))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.13 + distance))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 500, thenHoldForDuration: hold)
    }

    func testWay1NewGame() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        sleep(3)
        button(app, "Neue Partie").tap()
        sleep(2)
        edgeSwipe(app, to: 0.35, hold: 0.6)
        sleep(2)
        edgeSwipe(app, to: 0.8)
        sleep(2)
        button(app, "Neue Partie").tap()
        sleep(1)
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        sleep(2)
        play(app, "e2", "e4", "Bauer")
        waitForStatus(app, "Dein Zug")
        sleep(2)
        button(app, "Tipp").tap()
        sleep(4)
        button(app, "Tipp").tap()
        sleep(4)
        button(app, "Tipp").tap()
        sleep(4)
        if app.buttons["Schließen"].exists { app.buttons["Schließen"].tap() }
        sleep(2)
        edgeSwipe(app, to: 0.8)
        sleep(3)
    }

    func testWay2End() throws {
        let app = launch("-partie", "e2e4,d7d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        sleep(3)
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        sleep(2)
        button(app, "Mehr").tap()
        sleep(1)
        button(app, "Aufgeben").tap()
        sleep(1)
        app.alerts.buttons["Aufgeben"].tap()
        XCTAssertTrue(button(app, "Partie auswerten").waitForExistence(timeout: 5))
        sleep(3)
        button(app, "Revanche").tap()
        sleep(5)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(3)
    }

    func testWay3Sheets() throws {
        let app = launch("-ohne-brett")
        XCTAssertTrue(button(app, "Physisches Brett verbinden").waitForExistence(timeout: 20))
        sleep(3)
        tapConnectBoard(app)
        sleep(2)
        pullSheet(app, by: 0.25, hold: 0.6)
        sleep(2)
        pullSheet(app, by: 0.7, hold: 0)
        sleep(3)
        app.buttons["Zu zweit"].tap()
        sleep(1)
        button(app, "Partie starten").tap()
        waitForStatus(app, "Weiß ist am Zug")
        play(app, "e2", "e4", "Bauer")
        sleep(1)
        button(app, "Mehr").tap()
        sleep(1)
        button(app, "An Computer übergeben").tap()
        sleep(2)
        pullSheet(app, by: 0.25, hold: 0.6)
        sleep(2)
        pullSheet(app, by: 0.7, hold: 0)
        sleep(3)
    }

    func testWay4Clock() throws {
        let app = launch("-partie", "e2e4,d7d5", "-restzeit", "200")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        sleep(2)
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        sleep(2)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        tapSquare(app, "e4")
        tapSquare(app, "d5")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        XCUIDevice.shared.orientation = .portrait
        sleep(4)
    }

    func testWay5Games() throws {
        let app = launch("-verlauf")
        let all = app.buttons["Alle"]
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        sleep(3)
        reveal(all, in: app)
        all.tap()
        sleep(2)
        app.swipeUp()
        sleep(1)
        app.swipeDown()
        sleep(1)
        app.swipeUp(velocity: .slow)
        sleep(1)
        let row = app.cells.element(boundBy: 3)
        row.swipeLeft()
        sleep(1)
        shoot("a5-wischen")
        if app.buttons["Löschen"].exists { app.buttons["Löschen"].tap() }
        sleep(2)
        app.cells.element(boundBy: 4).tap()
        sleep(3)
        edgeSwipe(app, to: 0.8)
        sleep(3)
    }

    func testWay6Settings() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        sleep(3)
        app.buttons["Einstellungen"].tap()
        sleep(2)
        button(app, "Coach").tap()
        sleep(2)
        edgeSwipe(app, to: 0.35, hold: 0.6)
        sleep(1)
        edgeSwipe(app, to: 0.8)
        sleep(2)
        app.swipeUp()
        sleep(1)
        button(app, "Darstellung").tap()
        sleep(1)
        app.buttons["Hell"].tap()
        sleep(3)
        shoot("a6-hell")
    }

    /// Schnelle Tipps, während noch etwas läuft.
    func testWay7Impatient() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        sleep(3)
        let start = button(app, "Neue Partie").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.doubleTap()
        sleep(3)
        shoot("a7-doppelt-1")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        shoot("a7-doppelt-2")
        if !button(app, "Neue Partie").exists { app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
        openReview(app)
        app.buttons["Mit dem Coach besprechen"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        sleep(3)
        let next = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.915))
        next.doubleTap()
        sleep(3)
        shoot("a7-highlight")
        next.doubleTap()
        sleep(3)
        shoot("a7-highlight-2")
    }

    /// Erste Partie überhaupt: leere Listen.
    func testEmpty() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Alle"].waitForExistence(timeout: 20))
        reveal(app.buttons["Alle"], in: app)
        app.buttons["Alle"].tap()
        sleep(1)
        for _ in 0..<12 {
            // Die erste Zelle ist die Monatsüberschrift, deshalb über die Zeile der Partie.
            let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS ' Züge' OR label CONTAINS ' Zug,'")).firstMatch
            guard cell.exists else { break }
            cell.swipeLeft()
            guard app.buttons["Löschen"].waitForExistence(timeout: 2) else { break }
            app.buttons["Löschen"].tap()
            sleep(1)
        }
        shoot("a8-partien-leer")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        shoot("a8-start-leer")
        app.swipeUp()
        sleep(1)
        shoot("a8-start-leer-unten")
    }

    func testHitches() throws {
        let app = launch("-verlauf")
        XCTAssertTrue(app.buttons["Alle"].waitForExistence(timeout: 20))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTHitchMetric(application: app)], options: options) {
            app.swipeUp()
            app.swipeDown()
        }
    }
}
