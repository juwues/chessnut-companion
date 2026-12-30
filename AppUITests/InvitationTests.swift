import XCTest

/// Einladungen von Lichess am oberen Rand, der Gegner ist eine Attrappe.
@MainActor
final class InvitationTests: UITestCase {
    /// Auf der Startseite wegwischen, dort wiederfinden, annehmen und nach der Partie um Revanche gebeten werden.
    func testInvitationAndRematch() throws {
        let app = launch("-online", "-einladung", "3")
        let banner = self.banner(app, "paul_c4 fordert dich heraus")
        XCTAssertTrue(banner.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Einladung von paul_c4 ansehen"].exists, "stünde sonst zweimal da")
        sleep(1)
        shoot("180-einladung-startseite")
        banner.swipeUp()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 5))
        let waiting = app.buttons["Einladung von paul_c4 ansehen"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
        sleep(1)
        shoot("181-einladung-weggewischt")
        reveal(waiting, in: app)
        waiting.tap()
        XCTAssertTrue(app.staticTexts["paul_c4 fordert dich heraus"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("182-einladung-annehmen")
        app.buttons["Annehmen"].tap()
        waitForStatus(app, "Dein Zug", timeout: 15)
        play(app, "e2", "e4", "weißer Bauer")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 10)
        let rematch = self.banner(app, "paul_c4 möchte eine Revanche")
        XCTAssertTrue(rematch.waitForExistence(timeout: 15))
        sleep(1)
        shoot("183-revanche")
        rematch.tap()
        XCTAssertTrue(app.navigationBars["Online"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["paul_c4 möchte eine Revanche"].waitForExistence(timeout: 5))
        XCTAssertTrue(rematch.waitForNonExistence(timeout: 5))
        XCTAssertFalse(button(app, "Weiterspielen").exists, "Die Partie davor ist vorbei")
        sleep(1)
        shoot("184-revanche-annehmen")
    }

    /// Gegen den Computer verdeckt das Banner weder Brett noch Uhr, und die Partie bleibt erhalten.
    func testInvitationDuringGame() throws {
        var app = launch("-online", "-einladung", "30", "-hell")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        play(app, "e2", "e4", "weißer Bauer")
        let banner = self.banner(app, "paul_c4 fordert dich heraus")
        XCTAssertTrue(banner.waitForExistence(timeout: 45))
        sleep(1)
        shoot("185-hell-einladung-partie")
        XCTAssertLessThan(banner.frame.maxY, app.descendants(matching: .any)["feld-a8"].frame.minY)
        // Länger, als die Einladung sonst steht: Unter dem Finger bleibt sie.
        banner.press(forDuration: 7)
        XCTAssertTrue(app.navigationBars["Online"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("186-hell-einladung-angetippt")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        app.terminate()

        app = launch("-online", "-einladung", "3", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(self.banner(app, "paul_c4 fordert dich heraus").waitForExistence(timeout: 30))
        sleep(1)
        shoot("187-einladung-grosse-schrift")
    }

    /// Solange online jemand wartet, stört nichts. Nach der Partie kommt die Einladung.
    func testInvitationWaitsForOnlineGame() throws {
        let app = launch("-online", "-einladung", "40")
        openOnline(app)
        button(app, "Gegner suchen").tap()
        waitForStatus(app, "Dein Zug", timeout: 15)
        play(app, "e2", "e4", "weißer Bauer")
        let banner = self.banner(app, "paul_c4 fordert dich heraus")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        XCTAssertFalse(banner.waitForExistence(timeout: 45))
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 15))
    }

    private func banner(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }
}
