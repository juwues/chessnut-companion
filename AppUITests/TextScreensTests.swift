import XCTest

/// Menüs, Dialoge und gescrollte Seiten, die sonst kein Test fotografiert. Nur zum Ansehen.
@MainActor
final class TextScreensTests: UITestCase {
    func testMenusAndSettings() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        button(app, "Vorlesen").tap()
        sleep(1)
        shoot("t-einstellungen-vorlesen")
        app.buttons["Nichts"].firstMatch.tap()
        sleep(1)
        openSettingsPage(app, "Physisches Brett")
        sleep(1)
        shoot("t-einstellungen-brett")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Deine Farbe").tap()
        sleep(1)
        shoot("t-farbe-menue")
        button(app, "Weiß").tap()
        sleep(1)
        button(app, "Engine").tap()
        sleep(1)
        shoot("t-engine-menue")
        button(app, "Maia 3, spielt").tap()
        sleep(1)
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        play(app, "e2", "e4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Vorlesen").tap()
        sleep(1)
        shoot("t-partie-vorlesen")
        app.buttons["Nichts"].firstMatch.tap()
        sleep(1)
        button(app, "Mehr").tap()
        sleep(1)
        shoot("t-partie-menue")
        button(app, "Aufgeben").tap()
        XCTAssertTrue(app.alerts.buttons["Aufgeben"].waitForExistence(timeout: 5))
        shoot("t-partie-aufgeben")
    }

    func testOnlineName() throws {
        let app = launch("-online")
        openOnline(app)
        app.buttons["Name"].tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("t-online-name")
    }

    func testCoachForWhom() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Zu zweit").waitForExistence(timeout: 20))
        reveal(button(app, "Zu zweit"), in: app, velocity: .slow)
        button(app, "Zu zweit").tap()
        XCTAssertTrue(app.staticTexts["Wer spielt?"].waitForExistence(timeout: 5))
        button(app, "Live-Coach").tap()
        sleep(1)
        shoot("t-zu-zweit-coach")
    }
}
