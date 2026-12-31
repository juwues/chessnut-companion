import XCTest

/// Was die App nach einem Update zeigt (P24). Alle anderen Tests laufen ohne die Zeile auf der Startseite.
@MainActor
final class NewsTests: UITestCase {
    private func row(_ app: XCUIApplication) -> XCUIElement { button(app, "Neu: ") }
    private func page(_ app: XCUIApplication) -> XCUIElement { app.navigationBars["Neuerungen"] }

    private func back(_ app: XCUIApplication) { app.navigationBars.buttons.element(boundBy: 0).tap() }

    /// Antippen führt zur Seite, von dort direkt zur Neuerung, und auf der Startseite ist die Sache damit erledigt.
    func testRowLeadsToNews() throws {
        let app = launch("-neuerungen")
        XCTAssertTrue(row(app).waitForExistence(timeout: 20))
        XCTAssertTrue(row(app).isHittable, "Auf dem kleinsten iPhone muss sie ohne Rollen zu sehen sein")
        sleep(1)
        shoot("95-neuerungen-start")
        row(app).tap()
        XCTAssertTrue(page(app).waitForExistence(timeout: 5))
        sleep(1)
        shoot("95-neuerungen-seite")
        let announcements = app.buttons["Ansagen einstellen"]
        reveal(announcements, in: app)
        shoot("95-neuerungen-seite-unten")
        announcements.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        back(app)
        XCTAssertTrue(page(app).waitForExistence(timeout: 5))
        let game = app.buttons["Letzte Partie ansehen"]
        for _ in 0..<4 where !game.isHittable { app.swipeDown() }
        game.tap()
        waitForReview(app)
        back(app)
        XCTAssertTrue(page(app).waitForExistence(timeout: 5))
        back(app)
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
        XCTAssertFalse(row(app).exists)
    }

    /// Das Kreuz räumt sie weg und sagt einmal, wo man alles wiederfindet. Dort steht auch die Version.
    func testDismissAndFindAgain() throws {
        let app = launch("-neuerungen", "-hell")
        XCTAssertTrue(row(app).waitForExistence(timeout: 20))
        sleep(1)
        shoot("96-neuerungen-hell-start")
        app.buttons["Neuerungen ausblenden"].tap()
        let hint = app.staticTexts["Du findest es unter Einstellungen, Neuerungen."]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertTrue(row(app).waitForNonExistence(timeout: 5))
        shoot("96-neuerungen-hell-ausgeblendet")
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        let entry = app.buttons["Neuerungen, Version 0.2"]
        reveal(entry, in: app)
        shoot("96-neuerungen-hell-einstellungen")
        entry.tap()
        XCTAssertTrue(page(app).waitForExistence(timeout: 5))
        sleep(1)
        shoot("96-neuerungen-hell-seite")
        // Von den Einstellungen gekommen, geht es dorthin zurück statt noch einmal hinein.
        let announcements = app.buttons["Ansagen einstellen"]
        reveal(announcements, in: app)
        announcements.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        back(app)
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
        XCTAssertFalse(row(app).exists)
    }

    /// Wer die App neu hat, für den ist nichts neu.
    func testNothingNewOnFirstStart() throws {
        let app = launch("-neuerungen", "-einfuehrung")
        let skip = app.buttons["Intro überspringen"]
        XCTAssertTrue(skip.waitForExistence(timeout: 20))
        skip.tap()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 10))
        XCTAssertFalse(row(app).waitForExistence(timeout: 2))
    }

    func testLargeType() throws {
        let app = launch("-neuerungen", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        reveal(row(app), in: app, velocity: .slow)
        sleep(1)
        shoot("97-neuerungen-grosse-schrift-start")
        row(app).tap()
        XCTAssertTrue(page(app).waitForExistence(timeout: 5))
        sleep(1)
        shoot("97-neuerungen-grosse-schrift-seite")
        reveal(app.buttons["Ansagen einstellen"], in: app, swipes: 6, velocity: .slow)
        shoot("97-neuerungen-grosse-schrift-seite-unten")
        XCTAssertTrue(app.buttons["Ansagen einstellen"].isHittable)
    }
}
