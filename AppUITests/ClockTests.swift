import XCTest

/// Bedenkzeit und große Uhr.
@MainActor
final class ClockTests: UITestCase {
    /// Auf ausgelasteten CI-Rechnern steht der Simulator beim Drehen mitunter mehrere Sekunden still.
    private let rotation: TimeInterval = 30

    private func clock(_ app: XCUIApplication, _ side: String) -> XCUIElement { app.descendants(matching: .any)["uhr-\(side)"] }

    /// Quer zeigt die Partie die große Uhr, hochkant das Brett. Alle anderen Bildschirme bleiben hochkant.
    func testBigClock() throws {
        let app = launch("-partie", "e2e4,d7d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
        XCTAssertLessThan(clock(app, "white").frame.minX, clock(app, "black").frame.minX)
        sleep(2)
        shoot("70-uhr")
        app.buttons["Anhalten"].tap()
        XCTAssertTrue(app.staticTexts["Uhr angehalten"].waitForExistence(timeout: 5))
        let held = clock(app, "white").value as? String
        sleep(2)
        XCTAssertEqual(clock(app, "white").value as? String, held)
        shoot("71-uhr-angehalten")
        app.buttons["Weiter"].tap()
        XCTAssertTrue(app.buttons["Anhalten"].waitForExistence(timeout: 5))
        app.buttons["Seiten tauschen"].tap()
        XCTAssertGreaterThan(clock(app, "white").frame.minX, clock(app, "black").frame.minX)
        // Der Knopf dreht zurück, obwohl das Telefon noch quer liegt.
        app.buttons["Zum Brett"].tap()
        waitForStatus(app, "Dein Zug", timeout: rotation)
        sleep(2)
        XCTAssertLessThan(app.frame.width, app.frame.height)
        XCUIDevice.shared.orientation = .portrait
        // Weg für die Ausrichtungssperre.
        button(app, "Mehr").tap()
        app.buttons["Große Uhr"].tap()
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.orientation = .portrait
        waitForStatus(app, "Dein Zug", timeout: rotation)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssertLessThan(app.frame.width, app.frame.height)
    }

    /// Der Hinweis des Live-Coachs steht auch neben der Uhr und führt zum Brett.
    func testCoachBesideTheClock() throws {
        let app = launch("-partie", "e2e4,d7d5", "-restzeit", "200")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        shoot("72-restzeit-hochkant")
        tapSquare(app, "d1")
        tapSquare(app, "g4")
        XCTAssertTrue(app.buttons["coach-meldung"].waitForExistence(timeout: 30))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Ansehen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("73-uhr-coach")
        app.buttons["Ansehen"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
    }

    /// Wer die Bedenkzeit überschreitet, verliert.
    func testClockRunsOut() throws {
        let app = launch("-hell", "-partie", "e2e4,d7d5", "-restzeit", "28")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(clock(app, "white").waitForExistence(timeout: rotation))
        sleep(1)
        shoot("74-hell-uhr-knapp")
        XCTAssertTrue(app.staticTexts["Verloren: Deine Zeit ist nach einem Zug abgelaufen"].waitForExistence(timeout: 40))
        shoot("75-hell-uhr-abgelaufen")
        app.buttons["Zum Brett"].tap()
        waitForStatus(app, "Verloren", timeout: rotation)
        XCTAssertTrue(button(app, "Partie auswerten").exists)
    }

    /// Bedenkzeit wählen, am Brett spielen, der Gegnerzug steht als Anweisung neben der Uhr.
    func testClockWithBoard() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        let limit = button(app, "Bedenkzeit")
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        // Alles passt ohne Rollen auf das kleinste iPhone.
        XCTAssertLessThan(limit.frame.maxY, button(app, "Partie starten").frame.minY)
        shoot("76-bedenkzeit")
        limit.tap()
        app.buttons["10 Min. + 5 Sek. je Zug"].tap()
        XCTAssertTrue(button(app, "Bedenkzeit, 10 Min. + 5 Sek.").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        XCTAssertTrue(app.buttons["Verstanden"].waitForExistence(timeout: 5))
        shoot("76b-hinweis-grosse-uhr")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["uhr-status"].waitForExistence(timeout: rotation))
        let instruction = app.staticTexts.matching(NSPredicate(format: "identifier == 'uhr-status' AND label CONTAINS ' zieht nach '")).firstMatch
        XCTAssertTrue(instruction.waitForExistence(timeout: 60))
        sleep(1)
        shoot("77-uhr-brettanweisung")
        // Wer die Uhr gesehen hat, braucht den Hinweis nicht mehr.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(button(app, "Mehr").waitForExistence(timeout: rotation))
        XCTAssertFalse(app.buttons["Verstanden"].exists)
    }

    /// Zu zweit heißen beide Seiten nach ihrer Farbe, und der letzte Zug steht bei dem, der ihn gemacht hat.
    func testClockForTwo() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Zu zweit"].waitForExistence(timeout: 20))
        app.buttons["Zu zweit"].tap()
        button(app, "Partie starten").tap()
        waitForStatus(app, "Weiß ist am Zug")
        tapSquare(app, "e2")
        tapSquare(app, "e4")
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(clock(app, "black").waitForExistence(timeout: rotation))
        XCTAssertEqual(clock(app, "black").label, "Schwarz, am Zug")
        XCTAssertEqual(clock(app, "white").label, "Weiß")
        sleep(2)
        shoot("78-uhr-zu-zweit")
    }
}
