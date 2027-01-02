import XCTest

/// Partie im Querformat: Brett neben allem anderen oder große Schachuhr (P25).
@MainActor
final class ClockTests: UITestCase {
    /// Auf ausgelasteten CI-Rechnern steht der Simulator beim Drehen mitunter mehrere Sekunden still.
    private let rotation: TimeInterval = 30

    private func clock(_ app: XCUIApplication, _ side: String) -> XCUIElement { app.descendants(matching: .any)["uhr-\(side)"] }

    /// 1. e4 d5, so steht das simulierte Brett schon da.
    private let onBoard = ["-partie", "e2e4,d7d5", "-brettstellung", "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR"]

    private func isWide(_ app: XCUIApplication) -> Bool { app.frame.width > app.frame.height }

    /// Auf dem Bildschirm steht quer das Brett neben allem anderen, auch mit Bedenkzeit. Was ein Fenster oder eine andere Seite öffnet, dreht zurück.
    func testBoardInLandscape() throws {
        let app = launch("-partie", "e2e4,d7d5", "-restzeit", "200")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        // Weg für die Ausrichtungssperre.
        button(app, "Mehr").tap()
        XCTAssertFalse(app.buttons["Große Schachuhr"].exists)
        button(app, "Quer anzeigen").tap()
        let tip = button(app, "Tipp"), corner = app.descendants(matching: .any)["feld-h1"], top = app.descendants(matching: .any)["feld-h8"]
        XCTAssertTrue(tip.wait(for: \.isHittable, toEqual: true, timeout: rotation))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertTrue(isWide(app))
        XCTAssertFalse(clock(app, "white").exists)
        // Das ganze Brett ist zu sehen, alles andere steht daneben.
        XCTAssertGreaterThanOrEqual(top.frame.minY, 0)
        XCTAssertLessThanOrEqual(corner.frame.maxY, app.frame.maxY)
        XCTAssertGreaterThan(tip.frame.minX, corner.frame.maxX)
        shoot("70-quer")
        let size = corner.frame.width
        tapSquare(app, "d1")
        tapSquare(app, "g4")
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        sleep(1)
        shoot("71-quer-meldung")
        nudge.tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        button(app, "Was wäre besser?").tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-2"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(corner.frame.width, size, accuracy: 0.5, "Jess nimmt dem Brett quer nichts weg")
        XCTAssertTrue(button(app, "Hinweis schließen").isHittable)
        shoot("72-quer-jess")
        button(app, "Zug zurücknehmen").tap()
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        sleep(1)
        shoot("73-quer-mehr")
        button(app, "Hochkant anzeigen").tap()
        XCTAssertTrue(app.navigationBars.buttons["Beenden"].waitForExistence(timeout: rotation))
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Beenden"].wait(for: \.isHittable, toEqual: true, timeout: rotation))
        sleep(2)
        app.buttons["Beenden"].tap()
        button(app, "Später weiterspielen").tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: rotation))
        sleep(2)
        XCTAssertFalse(isWide(app), "Die Startseite ist hochkant, obwohl das Gerät noch quer liegt")
    }

    /// Ein Bauer erreicht quer die letzte Reihe: Die Auswahl der Figur passt ins Bild.
    func testPromotionAndResultInLandscape() throws {
        let app = launch("-hell", "-partie", "a2a4,b7b5,a4b5,a7a6,b5a6,c8b7,a6b7,d8c8")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Beenden"].wait(for: \.isHittable, toEqual: true, timeout: rotation))
        sleep(2)
        tapSquare(app, "b7")
        tapSquare(app, "a8")
        XCTAssertTrue(app.buttons["Dame"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("74-hell-quer-umwandlung")
        app.buttons["Dame"].tap()
        waitForPiece(app, "a8", "weiße Dame")
        app.buttons["Beenden"].tap()
        button(app, "Aufgeben").tap()
        XCTAssertTrue(app.alerts.buttons["Aufgeben"].waitForExistence(timeout: 5))
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 10)
        sleep(1)
        shoot("75-hell-quer-ergebnis")
        XCTAssertTrue(app.buttons["Schließen"].isHittable)
        button(app, "Partie auswerten").tap()
        XCTAssertTrue(app.navigationBars["Partiedetails"].waitForExistence(timeout: rotation))
        sleep(1)
        XCTAssertFalse(isWide(app))
    }

    /// Am Bluetooth-Schachbrett wird das Gerät quer zur Schachuhr, hochkant ist das Brett zurück.
    func testBigClock() throws {
        let app = launch(onBoard + ["-restzeit", "200"])
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
        XCTAssertLessThan(clock(app, "white").frame.minX, clock(app, "black").frame.minX)
        sleep(2)
        shoot("76-uhr")
        app.buttons["Anhalten"].tap()
        XCTAssertTrue(app.staticTexts["Uhr angehalten"].waitForExistence(timeout: 5))
        let held = clock(app, "white").value as? String
        sleep(2)
        XCTAssertEqual(clock(app, "white").value as? String, held)
        shoot("77-uhr-angehalten")
        app.buttons["Weiter"].tap()
        XCTAssertTrue(app.buttons["Anhalten"].waitForExistence(timeout: 5))
        app.buttons["Seiten tauschen"].tap()
        XCTAssertGreaterThan(clock(app, "white").frame.minX, clock(app, "black").frame.minX)
        // Der Knopf dreht zurück, obwohl das Telefon noch quer liegt.
        app.buttons["Zum Brett"].tap()
        waitForStatus(app, "Dein Zug", timeout: rotation)
        sleep(2)
        XCTAssertFalse(isWide(app))
        XCUIDevice.shared.orientation = .portrait
        // Weg für die Ausrichtungssperre.
        button(app, "Mehr").tap()
        app.buttons["Große Schachuhr"].tap()
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
    }

    /// Meldet sich Jess, steht das auch unter der Uhr. Zum Lesen kommt das Brett dazu, danach die Uhr zurück.
    func testCoachBesideTheClock() throws {
        let app = launch("-partie", "e2e4,d7d5", "-restzeit", "200", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        XCTAssertTrue(app.navigationBars.buttons["Beenden"].waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        let look = app.buttons["Ansehen"]
        XCTAssertTrue(look.waitForExistence(timeout: 60))
        shoot("78-uhr-coach")
        look.tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(clock(app, "white").waitForNonExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(isWide(app))
        shoot("79-uhr-coach-offen")
        XCTAssertLessThan(app.buttons["Beenden"].frame.maxX, app.frame.midX, "Am echten Brett steht der Text links")
        button(app, "Hinweis schließen").tap()
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: 10))
    }

    /// Wer die Bedenkzeit überschreitet, verliert. Dann zählt auch quer, wie es ausging und wie es weitergeht.
    func testClockRunsOut() throws {
        let app = launch(["-hell"] + onBoard + ["-restzeit", "28"])
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
        sleep(1)
        shoot("80-hell-uhr-knapp")
        waitForStatus(app, "Verloren", timeout: 40)
        sleep(1)
        shoot("81-hell-uhr-abgelaufen")
        XCTAssertTrue(button(app, "Partie auswerten").isHittable)
        XCTAssertTrue(isWide(app))
    }

    /// Bedenkzeit wählen, am Brett spielen, der Gegnerzug steht als Anweisung neben der Uhr.
    func testClockWithBoard() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        let limit = button(app, "Bedenkzeit")
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        // Alles passt ohne Rollen auf das kleinste iPhone.
        XCTAssertLessThan(limit.frame.maxY, button(app, "Partie starten").frame.minY)
        shoot("82-bedenkzeit")
        limit.tap()
        app.buttons["10 Min. + 5 Sek. je Zug"].tap()
        XCTAssertTrue(button(app, "Bedenkzeit, 10 Min. + 5 Sek.").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["uhr-status"].waitForExistence(timeout: rotation))
        let instruction = app.staticTexts.matching(NSPredicate(format: "identifier == 'uhr-status' AND label CONTAINS ' zieht nach '")).firstMatch
        XCTAssertTrue(instruction.waitForExistence(timeout: 60))
        sleep(1)
        shoot("83-uhr-brettanweisung")
    }

    /// Zu zweit am Bluetooth-Schachbrett gibt es die Uhr auch ohne Bedenkzeit. Beide Seiten heißen nach ihrer Farbe, und der letzte Zug steht bei dem, der ihn gemacht hat.
    func testClockForTwo() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        openTwoPlayer(app)
        button(app, "Partie starten").tap()
        waitForStatus(app, "Schwarz ist am Zug", timeout: 20)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(clock(app, "black").waitForExistence(timeout: rotation))
        XCTAssertEqual(clock(app, "black").label, "Schwarz, am Zug")
        XCTAssertEqual(clock(app, "white").label, "Weiß")
        sleep(2)
        shoot("84-uhr-zu-zweit")
    }
}
