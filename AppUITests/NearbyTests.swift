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

        openExits(app)
        XCTAssertTrue(button(app, "Remis anbieten").isEnabled)
        sleep(1)
        shoot("113b-beenden")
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

    /// Wer einlädt, erlaubt Coach und Tipps für beide, aber jeweils nur einmal. Nach der Meldung des Coachs muss der andere dem Zurücknehmen zustimmen.
    func testHelpForBoth() throws {
        let app = launch("-mitspieler")
        openTwoPhones(app)
        button(app, "Deine Farbe").tap()
        XCTAssertTrue(app.buttons["Weiß"].waitForExistence(timeout: 5))
        app.buttons["Weiß"].tap()
        XCTAssertTrue(app.buttons["Hilfe von Jess, Aus"].waitForExistence(timeout: 5))
        app.buttons["Hilfe von Jess, Aus"].tap()
        XCTAssertTrue(app.buttons["Für beide"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("122-hilfe-auswahl")
        app.buttons["Für beide"].tap()
        XCTAssertTrue(app.buttons["Hilfe von Jess, Für beide"].waitForExistence(timeout: 5))
        let limit = app.buttons["Hilfe pro Person, Unbegrenzt"]
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        reveal(limit, in: app, above: button(app, "Einladen"))
        limit.tap()
        XCTAssertTrue(app.buttons["Je 1-mal"].waitForExistence(timeout: 5))
        app.buttons["Je 1-mal"].tap()
        XCTAssertTrue(app.buttons["Hilfe pro Person, Je 1-mal"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("122b-hilfe-hoechstzahl")
        button(app, "Einladen").tap()

        waitForStatus(app, "Dein Zug", timeout: 20)
        let note = app.staticTexts["Ihr habt beide höchstens 1\u{00A0}Tipp und 1\u{00A0}Meldung von Jess."]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let hint = button(app, "1 Tipp")
        XCTAssertTrue(hint.exists)
        sleep(1)
        shoot("123-hilfe-erlaubt")
        XCTAssertLessThanOrEqual(note.frame.maxY, hint.frame.minY)
        button(app, "Mehr").tap()
        let liveCoach = button(app, "Live-Coach")
        XCTAssertTrue(liveCoach.waitForExistence(timeout: 5))
        sleep(1)
        shoot("124-hilfe-mehr")
        liveCoach.tap()
        XCTAssertTrue(app.staticTexts["Live-Coach aus"].waitForExistence(timeout: 5))
        button(app, "Mehr").tap()
        liveCoach.tap()

        play(app, "e2", "e4", "weißer Bauer")
        XCTAssertTrue(note.waitForNonExistence(timeout: 5))
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        waitForStatus(app, "Dein Zug", timeout: 5)
        hint.tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        sleep(1)
        shoot("125-hilfe-tipp")

        // Der Läufer geht verloren, der andere hat aber schon weitergespielt.
        play(app, "f1", "a6", "weißer Läufer")
        waitForPiece(app, "c6", "schwarzer Springer", timeout: 10)
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        sleep(1)
        shoot("126-hilfe-meldung")
        nudge.tap()
        XCTAssertTrue(button(app, "Zug zurücknehmen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("127-hilfe-gespraech")
        // Zu sehen ist die Stellung, bevor der andere geantwortet hat.
        waitForPiece(app, "b8", "schwarzer Springer")
        waitForPiece(app, "a6", "weißer Läufer")
        button(app, "Zug zurücknehmen").tap()
        waitForPiece(app, "f1", "weißer Läufer", timeout: 10)
        waitForPiece(app, "b8", "schwarzer Springer")
        waitForStatus(app, "Dein Zug", timeout: 5)
        XCTAssertFalse(nudge.exists)
        // Beides ist verbraucht, auch wenn die Stellung wieder dieselbe ist. Den letzten Tipp kann man noch einmal ansehen.
        XCTAssertTrue(button(app, "Tipp").isEnabled)
        play(app, "g1", "f3", "weißer Springer")
        waitForPiece(app, "c6", "schwarzer Springer", timeout: 10)
        waitForStatus(app, "Dein Zug", timeout: 5)
        XCTAssertTrue(button(app, "0 Tipps").waitForExistence(timeout: 5))
        XCTAssertFalse(button(app, "0 Tipps").isEnabled)
        button(app, "Mehr").tap()
        XCTAssertTrue(liveCoach.waitForExistence(timeout: 5))
        XCTAssertFalse(liveCoach.isEnabled)
        sleep(1)
        shoot("128-hilfe-verbraucht")
    }

    /// Mit dem Code beitreten. Der andere ist eine Weile weg, der eigene Zug kommt danach an.
    func testJoinAndReconnect() throws {
        let app = launch("-mitspieler", "-abbruch")
        XCTAssertTrue(app.buttons["Zu zweit"].waitForExistence(timeout: 20))
        app.open(try XCTUnwrap(URL(string: "io.github.juwues.chessnutcompanion://partie?v=1&i=11111111-2222-4333-8444-555555555555&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&f=white")))
        XCTAssertTrue(app.staticTexts["Geräte werden verbunden"].waitForExistence(timeout: 5))
        shoot("116-beitreten")
        waitForPiece(app, "e4", "weißer Bauer", timeout: 25)
        waitForStatus(app, "Dein Zug", timeout: 5)
        XCTAssertTrue(app.staticTexts["Anna hat die Partie gerade nicht offen"].waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertFalse(lastMove(app, "Bauer nach e4").exists)
        shoot("117-getrennt")
        play(app, "e7", "e5", "schwarzer Bauer")
        waitForPiece(app, "f3", "weißer Springer", timeout: 25)
        XCTAssertFalse(app.staticTexts["Anna hat die Partie gerade nicht offen"].exists)
    }

    /// Beide sehen jederzeit, ob und warum die Verbindung hakt. Wann welcher Zustand gilt, prüfen die Kern-Tests.
    func testContact() throws {
        for (state, label, card) in [
            ("verbunden", "Verbunden", nil),
            ("schwach", "Verbindung ist schwach", "Dein Zug ist unterwegs"),
            ("weg", "Gerade nicht da", "Anna hat die Partie gerade nicht offen"),
            ("verloren", "Nicht verbunden", "Verbindung zu Anna verloren"),
            ("gesucht", "Wird gesucht", "Anna wird gesucht"),
        ] as [(String, String, String?)] {
            for look in [[], ["-hell"]] {
                let app = launch(["-geraete", state] + look)
                XCTAssertTrue(app.staticTexts[label].waitForExistence(timeout: 20), state)
                if let card { XCTAssertTrue(app.staticTexts[card].waitForExistence(timeout: 15), card) }
                sleep(1)
                shoot("128-verbindung-\(state)\(look.isEmpty ? "" : "-hell")")
                app.terminate()
            }
        }
        let app = launch("-geraete", "verloren", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL")
        XCTAssertTrue(app.staticTexts["Verbindung zu Anna verloren"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("128-verbindung-grosse-schrift")
        button(app, "Beenden").tap()
        sleep(1)
        shoot("128-verbindung-beenden")
    }

    /// Der andere kommt nicht wieder. Hell und mit großer Schrift, dazu das Scannen ohne Kamera.
    func testGoOnAtOnePhone() throws {
        let app = launch("-mitspieler", "-verlassen", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openTwoPhones(app)
        let help = button(app, "Hilfe von Jess")
        reveal(help, in: app, above: button(app, "Einladen"))
        help.tap()
        XCTAssertTrue(app.buttons["Nur für dein Gegenüber"].waitForExistence(timeout: 5))
        app.buttons["Nur für dein Gegenüber"].tap()
        XCTAssertTrue(app.buttons["Hilfe von Jess, Nur für dein Gegenüber"].waitForExistence(timeout: 5))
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
        sleep(1)
        shoot("120b-hell-hilfe-nur-anna")
        XCTAssertFalse(button(app, "Tipp").exists)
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
