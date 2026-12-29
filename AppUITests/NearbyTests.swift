import XCTest

/// Partien an zwei iPhones. Am anderen sitzt eine Attrappe (siehe App/Demo/DemoPartner.swift), das Netz dazwischen ist simuliert.
@MainActor
final class NearbyTests: UITestCase {
    /// Einladen, spielen, Remis ablehnen, zurücknehmen, aufgeben, Revanche.
    func testInviteAndPlay() throws {
        let app = launch("-mitspieler")
        openTwoPhones(app)
        let name = app.textFields["Dein Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Ben\n")
        button(app, "Deine Farbe").tap()
        XCTAssertTrue(app.buttons["Weiß"].waitForExistence(timeout: 5))
        app.buttons["Weiß"].tap()
        XCTAssertTrue(app.buttons["Deine Farbe, Weiß"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("110-zwei-iphones")
        button(app, "Einladen").tap()
        XCTAssertTrue(app.descendants(matching: .any)["einladung"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Eure Geräte verbinden sich über WLAN. Schaltet es auf beiden ein, Internet braucht ihr nicht."].exists)
        shoot("111-einladen")

        waitForStatus(app, "Dein Zug", timeout: 15)
        XCTAssertTrue(app.staticTexts["Anna"].exists)
        XCTAssertFalse(button(app, "Tipp").exists)
        play(app, "e2", "e4", "weißer Bauer")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        waitForStatus(app, "Dein Zug", timeout: 5)
        sleep(1)
        shoot("112-partie")
        play(app, "g1", "f3", "weißer Springer")
        waitForPiece(app, "c6", "schwarzer Springer", timeout: 10)
        play(app, "f1", "c4", "weißer Läufer")
        waitForPiece(app, "f6", "schwarzer Springer", timeout: 10)
        XCTAssertTrue(app.staticTexts["Anna bietet Remis an."].waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertFalse(lastMove(app, "Springer nach f6").exists)
        shoot("113-remis")
        app.buttons["Ablehnen"].tap()
        XCTAssertTrue(app.staticTexts["Anna bietet Remis an."].waitForNonExistence(timeout: 5))
        XCTAssertTrue(lastMove(app, "Springer nach f6").waitForExistence(timeout: 5))

        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Zug zurücknehmen").waitForExistence(timeout: 5))
        button(app, "Zug zurücknehmen").tap()
        waitForPiece(app, "f1", "weißer Läufer", timeout: 10)
        waitForPiece(app, "g8", "schwarzer Springer")
        waitForStatus(app, "Dein Zug", timeout: 5)

        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 5)
        let rematch = button(app, "Revanche gegen Anna")
        XCTAssertTrue(rematch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("114-ergebnis")
        reveal(rematch, in: app)
        rematch.tap()
        // Mit getauschten Farben beginnt jetzt der andere.
        waitForPiece(app, "e4", "weißer Bauer", timeout: 20)
        waitForStatus(app, "Dein Zug", timeout: 5)
        sleep(1)
        shoot("115-revanche")
    }

    /// Mit dem Code beitreten. Der andere ist eine Weile weg, der eigene Zug kommt danach an.
    func testJoinAndReconnect() throws {
        let app = launch("-mitspieler", "-abbruch")
        XCTAssertTrue(app.buttons["Zu zweit"].waitForExistence(timeout: 20))
        app.open(try XCTUnwrap(URL(string: "io.github.juwues.chessnutcompanion://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white")))
        XCTAssertTrue(app.staticTexts["Geräte werden verbunden"].waitForExistence(timeout: 5))
        shoot("116-beitreten")
        waitForPiece(app, "e4", "weißer Bauer", timeout: 15)
        waitForStatus(app, "Dein Zug", timeout: 5)
        XCTAssertTrue(app.staticTexts["Nicht mit Anna verbunden"].waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertFalse(lastMove(app, "Bauer nach e4").exists)
        shoot("117-getrennt")
        play(app, "e7", "e5", "schwarzer Bauer")
        waitForPiece(app, "f3", "weißer Springer", timeout: 25)
        XCTAssertFalse(app.staticTexts["Nicht mit Anna verbunden"].exists)
    }

    /// Der andere kommt nicht wieder. Hell und mit großer Schrift, dazu das Scannen ohne Kamera.
    func testGoOnAtOnePhone() throws {
        let app = launch("-mitspieler", "-verlassen", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openTwoPhones(app)
        sleep(1)
        shoot("118-hell-zwei-iphones")
        button(app, "Code scannen").tap()
        XCTAssertTrue(app.staticTexts["Die App darf die Kamera nicht benutzen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("119-hell-ohne-kamera")
        app.buttons["Schließen"].tap()
        button(app, "Einladen").tap()
        XCTAssertTrue(app.descendants(matching: .any)["einladung"].waitForExistence(timeout: 5))
        shoot("120-hell-einladen")
        // Die Farbe ist gelost, der andere geht nach seinem ersten Zug.
        XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 15))
        if app.staticTexts.matching(NSPredicate(format: "identifier == 'status' AND label == 'Dein Zug'")).firstMatch.waitForExistence(timeout: 3),
           app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'feld-e4' AND label CONTAINS 'weißer Bauer'")).firstMatch.exists == false {
            play(app, "e2", "e4", "weißer Bauer")
        }
        let goOn = button(app, "Hier zu zweit weiterspielen")
        XCTAssertTrue(goOn.waitForExistence(timeout: 15))
        reveal(goOn, in: app)
        shoot("121-hell-getrennt")
        goOn.tap()
        app.alerts.buttons["Weiterspielen"].tap()
        XCTAssertTrue(button(app, "Tipp").waitForExistence(timeout: 5))
    }

    private func openTwoPhones(_ app: XCUIApplication) {
        let start = button(app, "Zu zweit")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<3 where start.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        start.tap()
        XCTAssertTrue(app.buttons["Jeder am eigenen Gerät"].waitForExistence(timeout: 5))
        app.buttons["Jeder am eigenen Gerät"].tap()
        XCTAssertTrue(button(app, "Einladen").waitForExistence(timeout: 5))
    }
}
