import XCTest

/// Läuft gegen echte Engines, aber simuliertes Brett (siehe App/Demo/Demo.swift).
@MainActor
final class CompanionUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
        app.launch()
        return app
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Bilder dicht hintereinander, um Übergänge zu beurteilen.
    private func burst(_ name: String) {
        for step in 1...8 { shoot("\(name)-\(step)") }
    }

    private func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func tapSquare(_ app: XCUIApplication, _ name: String) {
        app.descendants(matching: .any)["feld-\(name)"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func waitForPiece(_ app: XCUIApplication, _ square: String, _ piece: String, timeout: TimeInterval = 5) {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "feld-\(square)", piece)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout), "\(piece) steht nicht auf \(square)")
    }

    private func waitForStatus(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 60) {
        // Gibt der Computer Schach, steht das vor „dein Zug“.
        let labels = text == "Dein Zug" ? [text, "Schach, dein Zug"] : [text]
        let status = app.staticTexts.matching(NSPredicate(format: "identifier == 'status' AND label IN %@", labels)).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: timeout), "Status „\(text)“ kam nicht")
    }

    /// Partie gegen Maia auf dem Bildschirm: Zug, Antwort, Tipp, Zurücknehmen, Aufgeben.
    func testPlayMaiaOnScreen() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        shoot("01-start")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        shoot("02-neue-partie")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "e2")
        shoot("03-figur-gewaehlt")
        tapSquare(app, "e4")
        waitForPiece(app, "e4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Tipp").tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        button(app, "Mehr verraten").tap()
        XCTAssertTrue(button(app, "Zug zeigen").waitForExistence(timeout: 5))
        button(app, "Zug zeigen").tap()
        // Alle drei Stufen stehen in einer Sprechblase.
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-3"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].exists)
        sleep(1)
        shoot("04-tipp")
        button(app, "Schließen").tap()
        button(app, "Zurücknehmen").tap()
        waitForPiece(app, "e2", "weißer Bauer")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 5)
        shoot("05-ergebnis")
    }

    /// Dritter Sieg in Folge: Frage zur Stärke, Vorsatz mit Bilanz, Erinnerung in der Revanche, Schnitt und Eröffnung in der Auswertung.
    func testProgressAfterTheGame() throws {
        let app = launch("-verlauf", "-partie", "e2e4,e7e5,f1c4,b8c6,d1h5,g8f6")
        winWithMate(app)
        XCTAssertTrue(app.staticTexts["Dein Vorsatz"].waitForExistence(timeout: 5))
        shoot("130-nach-der-partie")
        // Die Auswertung läuft von selbst.
        XCTAssertTrue(app.staticTexts["In dieser Partie hast du kein Matt zugelassen."].waitForExistence(timeout: 90))
        app.swipeUp()
        sleep(1)
        shoot("131-vorsatz-mit-bilanz")
        app.swipeDown()
        button(app, "Ja, etwas schwerer").tap()
        let reply = app.staticTexts["Abgemacht. Dein nächster Gegner: Hobbyspieler, Elo 1600."]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertLessThanOrEqual(reply.frame.maxY, button(app, "Partie auswerten").frame.minY)
        shoot("132-staerke-vereinbart")
        let rematch = button(app, "Revanche mit Schwarz")
        for _ in 0..<4 where !rematch.isHittable { app.swipeUp(velocity: .slow) }
        rematch.tap()
        waitForStatus(app, "Dein Zug")
        app.navigationBars.buttons.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mattangriff ab Zug 3'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where row.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        sleep(1)
        shoot("134-partien-wiedererkennen")
        row.tap()
        XCTAssertTrue(app.staticTexts["Im Vergleich"].waitForExistence(timeout: 90))
        sleep(1)
        shoot("135-eigener-schnitt-1")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shoot("135-eigener-schnitt-2")
    }

    /// Vor dem ersten eigenen Zug erinnert der Coach an den Vorsatz, danach nicht mehr.
    func testReminderBeforeTheFirstMove() throws {
        let app = launch("-verlauf")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        XCTAssertTrue(app.staticTexts["Dein Vorsatz"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("133-erinnerung")
        let isWhite = app.descendants(matching: .any)["feld-a1"].frame.minY > app.descendants(matching: .any)["feld-a8"].frame.minY
        tapSquare(app, isWhite ? "a2" : "a7")
        tapSquare(app, isWhite ? "a3" : "a6")
        waitForPiece(app, isWhite ? "a3" : "a6", isWhite ? "weißer Bauer" : "schwarzer Bauer")
        XCTAssertTrue(app.staticTexts["Dein Vorsatz"].waitForNonExistence(timeout: 5))
    }

    /// Hell und mit sehr großer Schrift.
    func testProgressLightWithLargeText() throws {
        let app = launch("-verlauf", "-partie", "e2e4,e7e5,f1c4,b8c6,d1h5,g8f6", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        winWithMate(app)
        for step in 1...4 {
            sleep(1)
            shoot("136-hell-nach-der-partie-\(step)")
            app.swipeUp()
        }
        button(app, "Partie auswerten").tap()
        XCTAssertTrue(app.buttons["Mit dem Coach durchgehen"].waitForExistence(timeout: 5))
        sleep(1)
        for step in 1...3 {
            app.swipeUp()
            sleep(1)
            shoot("137-hell-schnitt-\(step)")
        }
    }

    private func winWithMate(_ app: XCUIApplication) {
        let resume = button(app, "Weiterspielen")
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "h5")
        tapSquare(app, "f7")
        waitForStatus(app, "Gewonnen", timeout: 5)
    }

    /// Zu zweit auf einem Bildschirm, dann übernimmt der Computer, dann wieder ein Mensch, am Ende die Auswertung für beide.
    func testTwoPlayersAndHandover() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Zu zweit").tap()
        XCTAssertTrue(app.buttons["Live-Coach, Aus"].waitForExistence(timeout: 5))
        shoot("50-zu-zweit-neue-partie")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Weiß ist am Zug")
        play(app, "e2", "e4", "weißer Bauer")
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        play(app, "d7", "d5", "schwarzer Bauer")
        waitForStatus(app, "Weiß ist am Zug", timeout: 5)
        button(app, "Tipp").tap()
        XCTAssertTrue(app.staticTexts["Für Weiß"].waitForExistence(timeout: 30))
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        sleep(1)
        shoot("51-zu-zweit-tipp")
        button(app, "Schließen").tap()

        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Computer spielt weiter").waitForExistence(timeout: 5))
        sleep(1)
        shoot("52-zu-zweit-menue")
        button(app, "Computer spielt weiter").tap()
        XCTAssertTrue(button(app, "Computer übernimmt").waitForExistence(timeout: 5))
        sleep(1)
        shoot("53-computer-uebernimmt")
        button(app, "Computer übernimmt").tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
        play(app, "b1", "c3", "weißer Springer")
        waitForStatus(app, "Dein Zug")

        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Mensch spielt weiter").waitForExistence(timeout: 5))
        sleep(1)
        shoot("54-mensch-uebernimmt")
        button(app, "Mensch spielt weiter").tap()
        waitForStatus(app, "Weiß ist am Zug", timeout: 5)
        play(app, "a2", "a3", "weißer Bauer")
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)

        button(app, "Mehr").tap()
        button(app, "Partie beenden").tap()
        XCTAssertTrue(app.alerts.buttons["Remis vereinbaren"].waitForExistence(timeout: 5))
        shoot("55-partie-beenden")
        app.alerts.buttons["Schwarz gibt auf"].tap()
        waitForStatus(app, "Weiß gewinnt", timeout: 5)
        sleep(1)
        shoot("56-zu-zweit-ergebnis")

        button(app, "Partie auswerten").tap()
        let guided = app.buttons["Mit dem Coach durchgehen"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: guided)], timeout: 180)
        XCTAssertTrue(app.staticTexts["Gewonnen: Schwarz hat nach drei Zügen aufgegeben"].exists)
        sleep(1)
        shoot("57-auswertung-weiss")
        app.buttons["Schwarz"].tap()
        XCTAssertTrue(app.staticTexts["Verloren: Schwarz hat nach drei Zügen aufgegeben"].waitForExistence(timeout: 5))
        shoot("58-auswertung-schwarz")
        app.swipeUp()
        sleep(1)
        // Bezeichnung und Wert einer Zeile sind für den Test ein gemeinsames Element.
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Computer ab Zug 2", "Computer ab Zug 2")).firstMatch.exists)
        shoot("59-auswertung-details")
    }

    /// Zu zweit meldet sich der Live-Coach nur auf Wunsch, auch nur für eine Seite, und hält niemanden auf. Hell und mit großer Schrift.
    func testLiveCoachForTwo() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let start = button(app, "Zu zweit")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<3 where start.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        start.tap()
        XCTAssertTrue(app.staticTexts["Wer spielt?"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("60-hell-zu-zweit")
        let coach = button(app, "Live-Coach")
        XCTAssertTrue(coach.waitForExistence(timeout: 5))
        for _ in 0..<3 where coach.frame.maxY > button(app, "Partie starten").frame.minY { app.swipeUp(velocity: .slow) }
        coach.tap()
        XCTAssertTrue(app.buttons["Nur für Weiß"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("60-hell-coach-fuer-wen")
        app.buttons["Nur für Weiß"].tap()
        XCTAssertTrue(app.buttons["Live-Coach, Nur für Weiß"].waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Weiß ist am Zug")
        play(app, "e2", "e4", "weißer Bauer")
        play(app, "d7", "d5", "schwarzer Bauer")
        play(app, "d1", "g4", "weiße Dame")
        XCTAssertTrue(app.buttons["coach-meldung"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Für Weiß"].exists)
        sleep(1)
        shoot("61-hell-zu-zweit-live-coach")
        XCTAssertLessThanOrEqual(button(app, "Hinweis schließen").frame.maxY, app.buttons["Drehen"].frame.minY)
        // Schwarz darf trotzdem sofort ziehen.
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        play(app, "c8", "g4", "schwarzer Läufer")
        XCTAssertFalse(app.buttons["coach-meldung"].exists)
    }

    /// Beide ziehen am Brett.
    func testTwoPlayersOnBoard() throws {
        let app = launch("-boardMoves", "e2e4,e7e5,g1f3")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Zu zweit").tap()
        button(app, "Partie starten").tap()
        waitForPiece(app, "f3", "weißer Springer", timeout: 20)
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        XCTAssertFalse(app.staticTexts["brettanweisung"].exists)
        sleep(1)
        shoot("62-zu-zweit-am-brett")
    }

    private func openOnline(_ app: XCUIApplication) {
        let online = app.buttons["Online"]
        XCTAssertTrue(online.waitForExistence(timeout: 20))
        for _ in 0..<3 where online.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        online.tap()
        XCTAssertTrue(app.navigationBars["Online"].waitForExistence(timeout: 5))
    }

    /// Tippt einen Namen ein, der noch nicht in der Reihe steht.
    private func enterFriend(_ app: XCUIApplication, _ name: String) {
        app.buttons["Name"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.buttons["Übernehmen"].isEnabled)
        field.typeText(name)
        app.alerts.buttons["Übernehmen"].tap()
        XCTAssertTrue(button(app, "\(name) herausfordern").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[name].isSelected)
    }

    /// Einen Freund über Lichess herausfordern, spielen, Remis annehmen, auswerten.
    func testOnlineAgainstAFriend() throws {
        let app = launch("-online")
        openOnline(app)
        // Ohne bisherige Gegner geht es ohne Tippen los.
        XCTAssertTrue(button(app, "Gegner suchen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Zufall"].isSelected)
        XCTAssertFalse(button(app, "Deine Farbe").exists)
        enterFriend(app, "ben")
        XCTAssertTrue(app.buttons["Deine Farbe, Zufall"].exists)
        sleep(1)
        shoot("70-online-freund")
        button(app, "ben herausfordern").tap()
        XCTAssertTrue(app.staticTexts["Warte auf ben"].waitForExistence(timeout: 5))
        shoot("71-online-warten")
        XCTAssertTrue(app.descendants(matching: .any)["online-meldung"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("72-online-abgelehnt")
        enterFriend(app, "anna_b")
        button(app, "anna_b herausfordern").tap()

        waitForStatus(app, "Dein Zug", timeout: 15)
        XCTAssertTrue(app.staticTexts["anna_b"].exists)
        XCTAssertFalse(button(app, "Tipp").exists)
        shoot("73-online-beginn")
        play(app, "e2", "e4", "weißer Bauer")
        waitForStatus(app, "Gegner ist am Zug", timeout: 5)
        shoot("74-online-gegner-am-zug")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        waitForStatus(app, "Dein Zug", timeout: 5)
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Zug zurücknehmen").waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Live-Coach"].exists)
        sleep(1)
        shoot("75-online-menue")
        button(app, "Große Uhr").tap()
        XCTAssertTrue(button(app, "Zum Brett").waitForExistence(timeout: 30))
        XCTAssertFalse(button(app, "Anhalten").exists)
        sleep(1)
        shoot("76-online-uhr")
        button(app, "Zum Brett").tap()
        XCTAssertTrue(button(app, "Remis anbieten").waitForExistence(timeout: 30))
        play(app, "g1", "f3", "weißer Springer")
        waitForPiece(app, "c6", "schwarzer Springer", timeout: 10)
        play(app, "f1", "c4", "weißer Läufer")
        XCTAssertTrue(app.staticTexts["anna_b bietet Remis an."].waitForExistence(timeout: 10))
        sleep(1)
        shoot("77-online-remis")
        app.buttons["Annehmen"].tap()
        waitForStatus(app, "Remis", timeout: 10)
        XCTAssertTrue(button(app, "Revanche gegen anna_b").exists)
        shoot("78-online-ergebnis")
        button(app, "Partie auswerten").tap()
        let guided = app.buttons["Mit dem Coach durchgehen"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: guided)], timeout: 180)
        sleep(1)
        shoot("79-online-auswertung")
    }

    /// Einen Link erstellen, jemand ohne Konto nimmt ihn an.
    func testInviteByLink() throws {
        let app = launch("-online")
        openOnline(app)
        app.buttons["Per Link"].tap()
        XCTAssertTrue(app.buttons["Per Link"].isSelected)
        XCTAssertTrue(app.buttons["Deine Farbe, Zufall"].exists)
        sleep(1)
        shoot("90-link-vorher")
        button(app, "Link erstellen").tap()
        XCTAssertTrue(app.buttons["Link verschicken"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("91-link-warten")
        waitForStatus(app, "Dein Zug", timeout: 20)
        XCTAssertTrue(app.staticTexts["Gast"].exists)
        shoot("92-link-partie")
        app.terminate()

        // Zurückgezogen, bevor ihn jemand annimmt, hell und mit sehr großer Schrift.
        let light = launch("-online", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openOnline(light)
        light.buttons["Per Link"].tap()
        button(light, "Link erstellen").tap()
        XCTAssertTrue(light.buttons["Link verschicken"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("93-link-grosse-schrift")
        light.buttons["Abbrechen"].tap()
        XCTAssertTrue(button(light, "Link erstellen").waitForExistence(timeout: 5))
    }

    /// Bei Lichess gespielte Partien ansehen, ältere nachladen, eine auswerten.
    func testEvaluateLichessGame() throws {
        var app = launch("-online")
        openGames(app)
        loadGames(app, from: "Von Lichess", shot: "94-partien-laden")
        let question = app.staticTexts["Welche Partie möchtest du auswerten?"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        sleep(1)
        shoot("95-partien-von-lichess")
        let older = app.buttons["Ältere Partien laden"]
        for _ in 0..<8 where !older.exists || !older.isHittable { app.swipeUp() }
        sleep(1)
        shoot("96-partien-von-lichess-unten")
        older.tap()
        XCTAssertTrue(older.waitForNonExistence(timeout: 20))
        // Nur bis zum Anfang: Ein Wisch darüber hinaus schließt das Fenster.
        for _ in 0..<12 where !question.isHittable { app.swipeDown() }
        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'anna_b' AND label CONTAINS '17 Züge'"))
        try XCTUnwrap(newest.allElementsBoundByIndex.first { $0.isHittable }).tap()
        let guided = app.buttons["Mit dem Coach durchgehen"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: guided)], timeout: 180)
        sleep(1)
        shoot("97-lichess-auswertung")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(newest.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("98-partieliste-mit-lichess")
        app.terminate()

        app = launch("-hell")
        openGames(app)
        loadGames(app, from: "Von Lichess")
        XCTAssertTrue(app.buttons["Bei Lichess anmelden"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("99-hell-lichess-anmelden")
    }

    private func openGames(_ app: XCUIApplication) {
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        let all = app.buttons["Alle"]
        for _ in 0..<4 where !all.exists || all.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        all.tap()
        XCTAssertTrue(app.buttons["Partien laden"].waitForExistence(timeout: 5))
    }

    private func loadGames(_ app: XCUIApplication, from source: String, shot: String? = nil) {
        app.buttons["Partien laden"].tap()
        XCTAssertTrue(app.buttons[source].waitForExistence(timeout: 5))
        if let shot {
            sleep(1)
            shoot(shot)
        }
        app.buttons[source].tap()
    }

    /// Zufallsgegner suchen, abbrechen, noch einmal suchen, Partie verlassen, fortsetzen und aufgeben.
    func testOnlineAgainstAStranger() throws {
        let app = launch("-online", "-herausforderung", "-hell")
        openOnline(app)
        XCTAssertTrue(app.staticTexts["paul_c4 fordert dich heraus"].waitForExistence(timeout: 5))
        app.buttons["Zufall"].tap()
        sleep(1)
        shoot("80-online-zufallsgegner")
        button(app, "Gegner suchen").tap()
        XCTAssertTrue(app.staticTexts["Suche Gegner"].waitForExistence(timeout: 5))
        shoot("81-online-suche")
        waitForStatus(app, "Dein Zug", timeout: 15)
        button(app, "Abbrechen").tap()
        waitForStatus(app, "Partie abgebrochen", timeout: 10)
        shoot("82-online-abgebrochen")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.buttons["Annehmen"].waitForExistence(timeout: 5))
        app.buttons["Annehmen"].tap()
        waitForStatus(app, "Dein Zug", timeout: 15)
        play(app, "e2", "e4", "weißer Bauer")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("83-online-startseite")
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug", timeout: 10)
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 10)
    }

    /// Ohne Anmeldung, dazu die Einrichtung mit sehr großer Schrift und eine Partie am verbundenen Brett.
    func testOnlineSignInLargeTextAndBoard() throws {
        var app = launch()
        openOnline(app)
        XCTAssertTrue(button(app, "Bei Lichess anmelden").waitForExistence(timeout: 5))
        sleep(1)
        shoot("84-online-anmelden")
        app.terminate()

        app = launch("-online", "-herausforderung", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openOnline(app)
        XCTAssertTrue(app.staticTexts["paul_c4 fordert dich heraus"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("85-online-grosse-schrift")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        sleep(1)
        shoot("85b-online-grosse-schrift-antworten")
        app.swipeUp()
        sleep(1)
        shoot("86-online-grosse-schrift-unten")
        app.terminate()

        app = launch("-online", "-herausforderung", "-boardMoves", "e2e4")
        openOnline(app)
        XCTAssertTrue(app.buttons["Annehmen"].waitForExistence(timeout: 5))
        app.buttons["Annehmen"].tap()
        waitForPiece(app, "e4", "weißer Bauer", timeout: 20)
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("87-online-am-brett")
    }

    /// Zwei ohne App gespielte Partien laden, auswerten und das Ergebnis nachtragen.
    func testLoadGamesFromBoard() throws {
        let app = launch("-speicher")
        let offer = app.buttons["2 Partien vom Brett laden"]
        XCTAssertTrue(offer.waitForExistence(timeout: 20))
        shoot("80-start-partien-auf-dem-brett")
        offer.tap()
        // Zuerst nur die neueste, auf dem Brett bleibt alles liegen.
        let newest = app.buttons["Neueste Partie laden"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        sleep(1)
        shoot("81-partien-vom-brett")
        newest.tap()
        XCTAssertTrue(app.staticTexts["Eine Partie geladen"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("81-neueste-geladen")
        app.switches["Ältere Partien laden"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let older = app.buttons["Ältere Partien laden"]
        XCTAssertTrue(older.waitForExistence(timeout: 5))
        sleep(1)
        shoot("81-aeltere-laden")
        older.tap()
        XCTAssertTrue(app.staticTexts["2 Partien geladen"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("82-partien-geladen")
        // Dieselbe Zeile steht verdeckt auch auf der Startseite.
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Partie vom Brett' AND label CONTAINS 'Ergebnis offen'"))
        try XCTUnwrap(rows.allElementsBoundByIndex.first { $0.isHittable }).tap()
        let guided = app.buttons["Mit dem Coach durchgehen"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: guided)], timeout: 180)
        let enter = app.buttons["Ergebnis eintragen"]
        XCTAssertTrue(enter.exists)
        sleep(1)
        shoot("83-ergebnis-offen")
        enter.tap()
        app.buttons["Weiß gewinnt"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Gewonnen: Die Partie endete nach'")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("84-ergebnis-eingetragen")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
        XCTAssertFalse(offer.exists)
        sleep(1)
        shoot("85-start-nach-dem-laden")
        app.swipeUp()
        app.buttons["Alle"].tap()
        XCTAssertTrue(app.buttons["Partien laden"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("86-partieliste")
        loadGames(app, from: "Vom Brett")
        XCTAssertTrue(app.staticTexts["Keine neue Partie auf dem Brett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("87-keine-neue-partie")
    }

    /// Ohne verbundenes Brett, hell und mit sehr großer Schrift.
    func testLoadGamesWithoutBoard() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        let all = app.buttons["Alle"]
        for _ in 0..<4 where !all.exists || all.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        all.tap()
        loadGames(app, from: "Vom Brett")
        XCTAssertTrue(app.staticTexts["Verbinde zuerst dein Brett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("88-hell-ohne-brett")
        app.buttons["Brett verbinden"].tap()
        XCTAssertTrue(app.staticTexts["Keine Partie auf dem Brett"].waitForExistence(timeout: 5))
    }

    private func play(_ app: XCUIApplication, _ from: String, _ to: String, _ piece: String) {
        tapSquare(app, from)
        tapSquare(app, to)
        waitForPiece(app, to, piece)
    }

    /// Dg4 stellt die Dame ein: Der Coach meldet sich, zeigt den besseren Zug, und der Zug lässt sich zurücknehmen.
    func testLiveCoach() throws {
        let app = launch("-partie", "e2e4,d7d5")
        let resume = button(app, "Weiterspielen")
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d1")
        tapSquare(app, "g4")
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        waitForStatus(app, "Gegner wartet kurz", timeout: 2)
        shoot("22-live-coach-meldung")
        let hint = button(app, "Tipp").frame
        nudge.tap()
        waitForStatus(app, "Gegner wartet auf dich", timeout: 2)
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("23-live-coach-offen")
        // Das ganze Brett und alle Knöpfe des Coachs bleiben im Bild.
        XCTAssertGreaterThanOrEqual(app.staticTexts["Gegner"].firstMatch.frame.minY, app.navigationBars.firstMatch.frame.maxY - 1)
        XCTAssertLessThanOrEqual(button(app, "Weiter").frame.maxY, app.buttons["Drehen"].frame.minY)
        // Zurücknehmen bietet jetzt der Coach an, nicht noch einmal die Leiste.
        XCTAssertTrue(app.buttons["Zug zurücknehmen"].exists)
        XCTAssertTrue(app.buttons["Zurücknehmen"].waitForNonExistence(timeout: 2))
        XCTAssertEqual(button(app, "Tipp").frame, hint, "Die anderen Werkzeuge bleiben, wo sie sind")
        button(app, "Was wäre besser?").tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-2"].waitForExistence(timeout: 5))
        // Gezeigt wird die Stellung vor dem Zug.
        waitForPiece(app, "d1", "weiße Dame")
        sleep(1)
        shoot("24-live-coach-besser")
        button(app, "Zug zurücknehmen").tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d1", "weiße Dame")
        XCTAssertFalse(app.descendants(matching: .any)["coach-nachricht-1"].exists)
    }

    /// Zug kommt vom Brett, der Gegnerzug leuchtet und wird angesagt.
    func testPlayOnBoard() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        shoot("06-start-verbunden")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        waitForStatus(app, "Gegner hat gezogen", timeout: 2)
        sleep(1)
        shoot("07-brett-leuchtet")
    }

    /// Am Brett steht groß, was zu tun ist, und die Lösung eines Tipps leuchtet dort.
    func testHintOnBoard() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        waitForStatus(app, "Dein Zug")
        let readAloud = app.switches["Züge und Coach vorlesen"]
        XCTAssertTrue(readAloud.isHittable, "Der Schalter soll ohne Rollen zu sehen sein")
        XCTAssertEqual(readAloud.value as? String, "0")
        readAloud.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(readAloud.value as? String, "1")
        sleep(1)
        shoot("111-am-brett-dein-zug")
        button(app, "Tipp").tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        button(app, "Mehr verraten").tap()
        let lit = app.staticTexts["Der gezeigte Zug leuchtet auf deinem Brett."]
        XCTAssertTrue(button(app, "Zug zeigen").waitForExistence(timeout: 5))
        XCTAssertFalse(lit.exists)
        button(app, "Zug zeigen").tap()
        XCTAssertTrue(lit.waitForExistence(timeout: 10))
        sleep(1)
        shoot("112-am-brett-tipp")
        button(app, "Schließen").tap()
        XCTAssertTrue(lit.waitForNonExistence(timeout: 5))
    }

    /// Dg4 kommt vom Brett: Der Coach meldet sich auch neben der großen Überschrift.
    func testLiveCoachOnBoard() throws {
        let app = launch("-hell", "-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 40))
        shoot("113-am-brett-coach-meldung")
        nudge.tap()
        XCTAssertTrue(button(app, "Was wäre besser?").waitForExistence(timeout: 5))
        sleep(1)
        shoot("114-am-brett-coach-offen")
        XCTAssertLessThanOrEqual(button(app, "Weiter").frame.maxY, app.buttons["Drehen"].frame.minY)
    }

    private func openReview(_ app: XCUIApplication) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hobbyspieler' AND label CONTAINS 'Elo 1500' AND label CONTAINS 'Verloren'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        // Ganz unten gehört der Rand dem System, ein Tipp auf eine halb sichtbare Zeile ginge ins Leere.
        for _ in 0..<4 where row.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        row.tap()
        let guided = app.buttons["Mit dem Coach durchgehen"]
        XCTAssertTrue(guided.waitForExistence(timeout: 10))
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: guided)
        wait(for: [ready], timeout: 180)
        sleep(1)
    }

    /// Stockfish wertet eine ganze Partie aus, dann führt der Coach durch die Highlights.
    func testGuidedReview() throws {
        let app = launch()
        openReview(app)
        shoot("08-auswertung-uebersicht")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Details"].exists)
        shoot("08b-auswertung-details")
        app.buttons["Mit dem Coach durchgehen"].tap()
        // Es geht sofort mit dem ersten Highlight los.
        let next = app.buttons["Nächstes Highlight"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Nur Highlights"].exists)
        XCTAssertFalse(app.buttons["Zurück"].isEnabled)
        let better = app.buttons["Was wäre besser gewesen?"]
        // Zu einem starken Zug gibt es keinen besseren, dann weiter zum nächsten Highlight.
        for _ in 0..<5 where !better.waitForExistence(timeout: 2) && next.exists { next.tap() }
        XCTAssertTrue(better.exists)
        sleep(1)
        shoot("10-coach-highlight")
        // Karte hochziehen und wieder ablegen: Das Brett wird zum Ausschnitt, der Text bekommt den Platz.
        let card = app.buttons["karte"]
        let resting = card.frame.minY
        app.swipeUp(velocity: .slow)
        sleep(1)
        shoot("10a-coach-karte-oben")
        XCTAssertLessThan(card.frame.minY, resting - 60)
        XCTAssertEqual(card.label, "Ganzes Brett zeigen")
        card.tap()
        sleep(1)
        XCTAssertEqual(card.frame.minY, resting, accuracy: 2)
        better.tap()
        let toggle = app.buttons["Gespielten Zug zeigen"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        sleep(2)
        shoot("10b-coach-besserer-zug")
        // Die Karte fährt so weit hoch, dass die ganze Antwort über der Leiste steht.
        XCTAssertLessThan(toggle.frame.maxY, next.frame.minY - 16)
        toggle.tap()
        XCTAssertTrue(app.buttons["Besseren Zug zeigen"].waitForExistence(timeout: 5))
        // Weitere feste Fragen stehen darunter. Schreiben kann man dem Coach nicht.
        XCTAssertEqual(app.textFields.count + app.textViews.count, 0)
        let point = app.buttons["Worauf kommt es jetzt an?"]
        XCTAssertTrue(point.exists)
        for _ in 0..<4 where point.frame.maxY > next.frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("10d-coach-fragen")
        point.tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bring zuerst deinen König'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        sleep(2)
        shoot("10e-coach-antwort")
        XCTAssertLessThan(reply.frame.maxY, next.frame.minY - 16)
        XCTAssertFalse(point.exists, "Die Frage ist jetzt die Nachricht des Nutzers")
        // Das gilt auch, wenn die Karte beim Fragen schon oben ist.
        var asked = 0, isRaised = true
        for _ in 0..<6 where next.exists {
            next.tap()
            // Wer selbst ziehen soll, bekommt das ganze Brett.
            if app.buttons["Zeig die Lösung"].waitForExistence(timeout: 1) { isRaised = false }
            guard better.waitForExistence(timeout: 2) else { continue }
            XCTAssertEqual(card.label, isRaised ? "Ganzes Brett zeigen" : "Mehr Platz zum Lesen")
            isRaised = true
            better.tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            sleep(1)
            XCTAssertLessThan(toggle.frame.maxY, app.buttons["Zurück"].frame.minY - 16)
            asked += 1
        }
        XCTAssertGreaterThan(asked, 0)
        app.buttons["Zum Abschluss"].tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("10c-coach-ende")
        app.buttons["Fertig"].tap()
        // Beide Wege öffnen sich zuverlässig und beginnen jedes Mal wieder vorn.
        for (way, first) in [("Vollständige Analyse", "Erstes Highlight"), ("Mit dem Coach durchgehen", "Nächstes Highlight"),
                             ("Vollständige Analyse", "Erstes Highlight"), ("Mit dem Coach durchgehen", "Nächstes Highlight")] {
            XCTAssertTrue(app.buttons[way].waitForExistence(timeout: 5))
            app.buttons[way].tap()
            XCTAssertTrue(app.buttons[first].waitForExistence(timeout: 5), way)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Vor und zwischen den Fehlern kann eine kleine Verbesserung liegen, das kann von Auswertung zu Auswertung wechseln.
    private func goToExercise(_ app: XCUIApplication) {
        let solution = app.buttons["Zeig die Lösung"]
        for _ in 0..<3 where !solution.waitForExistence(timeout: 3) { app.buttons["Nächstes Highlight"].tap() }
        XCTAssertTrue(solution.exists)
    }

    /// Fehlversuch, neuer Versuch, Lösung, Nachfrage, dann ab hier gegen den Computer weiterspielen und zurück an dieselbe Stelle.
    func testSolveMistakes() throws {
        let app = launch("-falle")
        openReview(app)
        let outlook = NSPredicate(format: "label CONTAINS 'einen Fehler' AND label CONTAINS 'eine verpasste Chance'")
        XCTAssertTrue(app.staticTexts.matching(outlook).firstMatch.exists)
        shoot("110-fehler-uebersicht")
        app.buttons["Mit dem Coach durchgehen"].tap()
        let solution = app.buttons["Zeig die Lösung"], hint = app.buttons["Gib mir einen Tipp"], again = app.buttons["Noch ein Versuch"]
        goToExercise(app)
        XCTAssertFalse(app.buttons["Ab hier weiterspielen"].exists)
        // Erst zieht noch der Gegner.
        sleep(2)
        shoot("111-fehler-suchen")
        waitForPiece(app, "f3", "weißer Springer")
        // Die Antworten sind immer zu sehen, ohne dass man rollt.
        let bar = app.buttons["Nächstes Highlight"]
        XCTAssertLessThan(solution.frame.maxY, bar.frame.minY)
        tapSquare(app, "f3")
        shoot("111b-fehler-figur-gewaehlt")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Springer")
        XCTAssertTrue(again.waitForExistence(timeout: 30))
        sleep(1)
        shoot("112-fehler-falsch")
        XCTAssertLessThan(again.frame.maxY, bar.frame.minY)
        again.tap()
        waitForPiece(app, "f3", "weißer Springer")
        XCTAssertFalse(again.waitForExistence(timeout: 1))
        hint.tap()
        sleep(1)
        shoot("113-fehler-tipp")
        XCTAssertFalse(hint.exists)
        XCTAssertLessThan(solution.frame.maxY, bar.frame.minY)
        play(app, "d3", "e4", "weißer Bauer")
        let flaw = app.buttons["Was ging bei meinem Zug schief?"]
        XCTAssertTrue(flaw.waitForExistence(timeout: 30))
        XCTAssertFalse(solution.exists)
        sleep(1)
        shoot("114-fehler-geloest")
        let next = app.buttons["Nächstes Highlight"]
        for _ in 0..<4 where flaw.frame.maxY > next.frame.minY - 16 { app.swipeUp(velocity: .slow) }
        flaw.tap()
        waitForPiece(app, "g1", "weißer König")
        sleep(2)
        shoot("115-fehler-erklaert")
        // Auch wenn die Karte länger ist als der Bildschirm, bleibt der Text in der Blase.
        let asked = app.buttons["Du: Was ging bei meinem Zug schief?"], title = app.staticTexts["Springer nicht gewonnen"]
        XCTAssertGreaterThan(title.frame.minY - asked.frame.maxY, 24)

        // Beim nächsten Fehler liegt die Karte wieder unten.
        goToExercise(app)
        let place = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9] von [0-9]'")).firstMatch.label
        sleep(2)
        XCTAssertEqual(app.buttons["karte"].label, "Mehr Platz zum Lesen")
        solution.tap()
        XCTAssertTrue(app.buttons["Gespielten Zug zeigen"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("116-fehler-aufgeloest")

        let onward = app.buttons["Ab hier weiterspielen"]
        for _ in 0..<4 where !onward.exists || onward.frame.maxY > app.buttons["Zurück"].frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("117-weiterspielen-knopf")
        onward.tap()
        let start = button(app, "Weiterspielen")
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        sleep(1)
        shoot("118-weiterspielen-fenster")
        start.tap()
        waitForStatus(app, "Dein Zug")
        sleep(1)
        shoot("119-weiterspielen-partie")
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        XCTAssertTrue(app.buttons["Noch einmal ab dieser Stellung"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("120-weiterspielen-ergebnis")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Mit dem Coach"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[place].exists)
        sleep(1)
        shoot("121-weiterspielen-zurueck")
        // Zurückgeblättert bleibt der gelöste Fehler gelöst.
        app.buttons["Zurück"].tap()
        if !flaw.waitForExistence(timeout: 3) { app.buttons["Zurück"].tap() }
        XCTAssertTrue(flaw.waitForExistence(timeout: 5))
        XCTAssertFalse(solution.exists)
    }

    /// Mit verbundenem Brett lässt sich die Stellung dort aufbauen. Hell und mit sehr großer Schrift.
    func testSolveMistakeOnBoardWithLargeText() throws {
        let app = launch("-falle", "-hell", "-boardMoves", "e2e4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        app.buttons["Mit dem Coach durchgehen"].tap()
        goToExercise(app)
        sleep(2)
        shoot("122-hell-fehler-suchen")
        let board = app.buttons["Ich probiere es am Brett"]
        for _ in 0..<4 where !board.exists || board.frame.maxY > app.buttons["Zurück"].frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("123-hell-fehler-antworten")
        board.tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("124-hell-fehler-am-brett")
        XCTAssertFalse(board.exists)
    }

    /// Nur zum Filmen, siehe „Bewegungen aufnehmen“ in ci.yml: Seitenwechsel mit Knöpfen in der Kopfleiste, dann der Rundgang mit dem Coach.
    func testMotion() throws {
        let app = launch("-partie", "e2e4,d7d5")
        openReview(app)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        openReview(app)
        app.buttons["Mit dem Coach durchgehen"].tap()
        let next = app.buttons["Nächstes Highlight"], back = app.buttons["Zurück"], card = app.buttons["karte"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for button in [next, next, back, card, next, back] {
            sleep(2)
            button.tap()
        }
        let better = app.buttons["Was wäre besser gewesen?"]
        for _ in 0..<5 where !better.waitForExistence(timeout: 2) && next.exists { next.tap() }
        better.tap()
        sleep(2)
        // Eine Frage, deren Antwort erst geladen wird: denkende Blase, dann Text.
        let point = app.buttons["Worauf kommt es jetzt an?"]
        if next.exists { next.tap(); sleep(2) }
        if point.exists, point.isHittable { point.tap(); sleep(3) }
        while next.exists { next.tap(); sleep(2) }
        app.buttons["Zum Abschluss"].tap()
        sleep(1)
        app.buttons["Fertig"].tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        sleep(1)
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        XCTAssertTrue(button(app, "Partie auswerten").waitForExistence(timeout: 5))
        sleep(1)
        button(app, "Partie auswerten").tap()
        sleep(2)
    }

    /// Nur zum Filmen, siehe „Bewegungen aufnehmen“ in ci.yml: Aufgabe öffnen, Fehlversuch, Hinweis, lösen, nächste Aufgabe, Lösung zeigen lassen.
    func testExerciseMotion() throws {
        let app = launch("-falle")
        openReview(app)
        app.buttons["Mit dem Coach durchgehen"].tap()
        let solution = app.buttons["Zeig die Lösung"], again = app.buttons["Noch ein Versuch"]
        goToExercise(app)
        sleep(3)
        tapSquare(app, "f3")
        tapSquare(app, "d4")
        XCTAssertTrue(again.waitForExistence(timeout: 30))
        sleep(2)
        // Ein Tipp aufs Brett genügt für den nächsten Versuch.
        tapSquare(app, "d4")
        sleep(2)
        app.buttons["Gib mir einen Tipp"].tap()
        sleep(2)
        let pawn = app.descendants(matching: .any)["feld-d3"], target = app.descendants(matching: .any)["feld-e4"]
        pawn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        let flaw = app.buttons["Was ging bei meinem Zug schief?"]
        XCTAssertTrue(flaw.waitForExistence(timeout: 30))
        sleep(2)
        if flaw.isHittable { flaw.tap() }
        sleep(2)
        goToExercise(app)
        sleep(3)
        solution.tap()
        sleep(3)
    }

    /// Klassische Analyse: Schrittweite umschalten, Coach dazuholen, Zug aus der Tabelle wählen.
    func testFullAnalysis() throws {
        let app = launch()
        openReview(app)
        app.buttons["Vollständige Analyse"].tap()
        XCTAssertTrue(app.buttons["Erstes Highlight"].waitForExistence(timeout: 5))
        app.buttons["Erstes Highlight"].tap()
        sleep(1)
        shoot("17-analyse-highlight")
        app.buttons["Zurück"].tap()
        app.switches["Nur Highlights"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let step = app.buttons["Erster Zug"]
        XCTAssertTrue(step.waitForExistence(timeout: 5))
        step.tap()
        XCTAssertTrue(app.buttons["Nächster Zug"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bauer nach e4'")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("18-analyse")
        app.buttons["Coach dazuholen"].tap()
        sleep(1)
        shoot("19-analyse-mit-coach")
        let idea = app.buttons["Was hat mein Gegner jetzt vor?"]
        XCTAssertTrue(idea.exists)
        for _ in 0..<4 where idea.frame.maxY > app.switches["Nur Highlights"].frame.minY { app.swipeUp(velocity: .slow) }
        idea.tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Dein Gegner will schnell'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertLessThan(reply.frame.maxY, app.switches["Nur Highlights"].frame.minY)
        shoot("19b-analyse-frage")
        let castling = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lange Rochade'")).firstMatch
        // Unter der festen Leiste gilt die Zeile als antippbar, der Tipp trifft aber die Leiste.
        let bar = app.switches["Nur Highlights"]
        for _ in 0..<8 where castling.frame.maxY > bar.frame.minY { app.swipeUp(velocity: .slow) }
        shoot("20-analyse-tabelle")
        castling.tap()
        XCTAssertTrue(castling.isSelected)
    }

    /// Hell und mit sehr großer Schrift bleibt die Auswertung lesbar und bedienbar.
    func testReviewLightWithLargeText() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        shoot("21-hell-uebersicht")
        app.swipeUp()
        shoot("21b-hell-vergleich")
        app.buttons["Mit dem Coach durchgehen"].tap()
        XCTAssertTrue(app.buttons["Nächstes Highlight"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("22-hell-highlight")
        app.swipeUp()
        sleep(1)
        shoot("22b-hell-highlight-text")
    }

    /// Hell bei normaler Schrift, der häufigste Fall.
    func testReviewLight() throws {
        let app = launch("-hell")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        shoot("40-hell-start")
        openReview(app)
        shoot("41-hell-uebersicht")
        app.swipeUp()
        sleep(1)
        shoot("41b-hell-uebersicht-gescrollt")
        app.buttons["Mit dem Coach durchgehen"].tap()
        XCTAssertTrue(app.buttons["Nächstes Highlight"].waitForExistence(timeout: 5))
        burst("42-uebergang")
        sleep(2)
        shoot("43-hell-coach-highlight")
        let better = app.buttons["Was wäre besser gewesen?"], next = app.buttons["Nächstes Highlight"]
        for _ in 0..<5 where !better.exists && next.exists { next.tap(); sleep(1) }
        better.tap()
        burst("43-uebergang")
        sleep(2)
        shoot("44-hell-coach-besser")
        XCTAssertLessThan(app.buttons["Gespielten Zug zeigen"].frame.maxY, app.buttons["Zurück"].frame.minY - 16)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Vollständige Analyse"].tap()
        XCTAssertTrue(app.buttons["Erstes Highlight"].waitForExistence(timeout: 5))
        app.buttons["Erstes Highlight"].tap()
        sleep(2)
        shoot("45-hell-analyse")
    }

    /// Hell und mit sehr großer Schrift muss alles lesbar und bedienbar bleiben.
    func testLightWithLargeText() throws {
        let app = launch("-hell", "-boardMoves", "e2e4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let start = button(app, "Neue Partie")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        shoot("15-hell-start")
        if !start.isHittable { app.swipeUp() }
        start.tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        shoot("16-hell-neue-partie")
        button(app, "Partie starten").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        sleep(1)
        shoot("17-hell-partie")
    }

    private func openSettingsPage(_ app: XCUIApplication, _ title: String) {
        // Beim Brett steht der Status mit in der Zeile.
        let row = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
    }

    /// Die Vorliebe steht in den Einstellungen, „Neue Partie“ übernimmt sie.
    func testSettingsAndStockfish() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        shoot("11-einstellungen")
        openSettingsPage(app, "Computer-Gegner")
        XCTAssertTrue(app.staticTexts["Maia-Modelle"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Tempo des Gegners").exists)
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Stockfish'")).firstMatch.tap()
        shoot("12-einstellungen-gegner")
        app.navigationBars.buttons.firstMatch.tap()
        openSettingsPage(app, "Coach")
        XCTAssertTrue(app.staticTexts["Erweiterte Intelligenz"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Live-Coach"].exists)
        XCTAssertFalse(app.buttons["Verbinden"].isEnabled)
        shoot("12-einstellungen-coach")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Engine, Stockfish"].exists)
        shoot("13-stockfish")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        shoot("14-gegen-stockfish")
    }

    /// Mit Schlüssel zeigt die Coach-Seite nur die Verbindung und das Trennen, kein Modell zur Wahl.
    func testClaudeConnected() throws {
        let app = launch("-schluessel")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach")
        XCTAssertTrue(app.staticTexts["Erweiterte Intelligenz"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Trennen"].isHittable)
        XCTAssertFalse(app.staticTexts["Claude im Coach"].exists)
        shoot("46-coach-verbunden")
    }

    /// Ein Einladungscode genügt. Ohne Zustimmung und mit falschem Code bleibt der Coach getrennt.
    func testInvitationCode() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach")
        let field = app.textFields["Einladungscode"], connect = app.buttons["Verbinden"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("sprinter")
        shoot("90-coach-einladungscode")
        connect.tap()
        XCTAssertTrue(app.alerts.buttons["Nicht erlauben"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("91-coach-einwilligung")
        app.alerts.buttons["Nicht erlauben"].tap()
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Verbunden"].exists)
        connect.tap()
        XCTAssertTrue(app.alerts.buttons["Erlauben"].waitForExistence(timeout: 5))
        app.alerts.buttons["Erlauben"].tap()
        let refused = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Dieser Code ist nicht gültig'")).firstMatch
        XCTAssertTrue(refused.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(refused.frame.maxY, connect.frame.minY, "Der Fehler steht direkt beim Feld")
        shoot("92-coach-code-falsch")
        field.tap()
        // Der Tipp setzt die Marke irgendwo ins Wort, deshalb erst ans Ende.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "springer")
        connect.tap()
        XCTAssertTrue(app.alerts.buttons["Erlauben"].waitForExistence(timeout: 5))
        app.alerts.buttons["Erlauben"].tap()
        XCTAssertTrue(app.buttons["Trennen"].waitForExistence(timeout: 5))
        XCTAssertFalse(refused.exists)
        shoot("93-coach-code-verbunden")
        app.buttons["Trennen"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.buttons["Eigenen Claude-Schlüssel verwenden"].tap()
        XCTAssertTrue(app.secureTextFields["Claude-API-Schlüssel"].waitForExistence(timeout: 5))
        XCTAssertFalse(field.exists)
        shoot("94-coach-eigener-schluessel")
    }

    /// Ist das Tageslimit erreicht, geht es mit den kurzen Texten weiter, und der Coach sagt, warum.
    func testDailyLimit() throws {
        let note = NSPredicate(format: "label CONTAINS 'Tageslimit ist erreicht'")
        // g4 öffnet den König, ohne dass sofort etwas verloren geht: Hier würde der Coach die KI fragen.
        var app = launch("-tageslimit", "-partie", "e2e4,e7e5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "g2")
        tapSquare(app, "g4")
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        nudge.tap()
        XCTAssertTrue(app.staticTexts.matching(note).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(button(app, "Was wäre besser?").isEnabled)
        sleep(1)
        shoot("95-tageslimit-partie")
        app.terminate()

        app = launch("-tageslimit")
        openReview(app)
        app.buttons["Mit dem Coach durchgehen"].tap()
        // Beim Durchgehen lenkt der Ausfall nicht ab, am Ende erklärt er die kurzen Texte.
        let next = app.buttons["Nächstes Highlight"], end = app.buttons["Zum Abschluss"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<12 where !end.waitForExistence(timeout: 1) { next.tap() }
        end.tap()
        XCTAssertTrue(app.staticTexts.matching(note).firstMatch.waitForExistence(timeout: 10))
        // Heute bringt ein zweiter Versuch nichts.
        XCTAssertFalse(app.buttons["Noch einmal"].exists)
        shoot("96-tageslimit-auswertung")
    }

    /// Der Regler nennt Stufen, die Elo-Zahl lässt sich genau eingeben, und unmögliche Werte werden erklärt.
    func testStrength() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.staticTexts["Gelegenheitsspieler"].waitForExistence(timeout: 5))
        // XCTest lässt den Regler auf dem vollen Rechner auch mal kurz vor dem Ziel los.
        for _ in 0..<3 where !button(app, "Elo 2600").exists { app.sliders["Stärke"].adjust(toNormalizedSliderPosition: 1) }
        XCTAssertTrue(button(app, "Elo 2600").waitForExistence(timeout: 5))
        shoot("35-staerke-oben")
        typeElo(app, "837")
        XCTAssertTrue(button(app, "Elo 837").waitForExistence(timeout: 5))
        // Stockfish beginnt höher, der Wunsch bleibt beim Zurückwechseln erhalten.
        chooseEngine(app, "Stockfish")
        XCTAssertTrue(button(app, "Elo 1320").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stockfish beginnt erst bei Elo 1320. Dein Gegner wird dadurch stärker."].exists)
        shoot("37-staerke-angesagt")
        chooseEngine(app, "Maia 3")
        XCTAssertTrue(button(app, "Elo 837").waitForExistence(timeout: 5))
        chooseEngine(app, "Stockfish")
        typeElo(app, "900", screenshot: "36-elo-eingeben")
        XCTAssertTrue(app.staticTexts["Unter 1320 geht es nur mit Maia 3."].waitForExistence(timeout: 5))
        shoot("37-elo-angepasst")
    }

    private func chooseEngine(_ app: XCUIApplication, _ name: String) {
        let row = button(app, "Engine")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let item = button(app, "\(name), spielt")
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        XCTAssertTrue(app.buttons["Engine, \(name)"].waitForExistence(timeout: 5))
    }

    /// Ein Wechsel beim Start gilt nur für diese Partie, die Vorliebe bleibt.
    func testEngineForOneGame() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.buttons["Engine, Maia 3"].waitForExistence(timeout: 5))
        chooseEngine(app, "Stockfish")
        shoot("47-engine-fuer-diese-partie")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        app.navigationBars.buttons.firstMatch.tap()
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.buttons["Engine, Maia 3"].waitForExistence(timeout: 5))
    }

    /// Eine neue Partie verdrängt die unterbrochene nicht: Sie steht in der Liste, lässt sich fortsetzen und löschen.
    func testInterruptedGames() throws {
        let app = launch("-partie", "e2e4,d7d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        shoot("38-start-weiterspielen")
        button(app, "Computer").tap()
        // Zuletzt Weiß, im Wechsel ist jetzt Schwarz dran.
        XCTAssertTrue(app.buttons["Deine Farbe, Im Wechsel"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Partie starten, Dein Gegner beginnt").exists)
        app.buttons["Deine Farbe, Im Wechsel"].tap()
        XCTAssertTrue(app.buttons["Im Wechsel, diesmal Schwarz"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("38-farbe-waehlen")
        app.buttons["Weiß"].tap()
        XCTAssertTrue(button(app, "Partie starten, Du beginnst").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        shoot("38-start-unterbrochen")
        button(app, "Alle").tap()
        let interrupted = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Unterbrochen'"))
        XCTAssertTrue(interrupted.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(interrupted.count, 2)
        shoot("39-partien-unterbrochen")
        // Die ältere der beiden: Auf d5 steht der schwarze Bauer.
        interrupted.element(boundBy: 1).tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d5", "schwarzer Bauer")
        waitForPiece(app, "e4", "weißer Bauer")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(interrupted.firstMatch.waitForExistence(timeout: 5))
        interrupted.element(boundBy: 1).swipeLeft()
        // Solange die Liste noch hereinfährt, geht der Wisch ins Leere.
        if !app.buttons["Löschen"].waitForExistence(timeout: 3) { interrupted.element(boundBy: 1).swipeLeft() }
        XCTAssertTrue(app.buttons["Löschen"].waitForExistence(timeout: 5))
        shoot("40-partie-loeschen")
        app.buttons["Löschen"].tap()
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: interrupted)
        XCTAssertEqual(XCTWaiter.wait(for: [one], timeout: 5), .completed)
    }

    /// Mit Brett geht es erst weiter, wenn die Figuren wieder stehen. Das simulierte Brett holt die Züge nach.
    func testResumeRestoresTheBoard() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "b1c3,c3b1,e2e4,d7d5")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        XCTAssertTrue(button(app, "Auf dem Bildschirm weiterspielen").exists)
        shoot("41-brett-aufstellen")
        waitForStatus(app, "Dein Zug")
        XCTAssertFalse(app.staticTexts["brettanweisung"].exists)
        shoot("42-brett-steht")
    }

    /// Mitten in der Partie ein Brett verbinden, aufbauen, dort ziehen, wieder trennen und auf dem Bildschirm weiterspielen.
    func testSwitchBoardDuringTheGame() throws {
        let app = launch("-partie", "e2e4,d7d5", "-getrennt", "-boardMoves", "b1c3,c3b1,e2e4,d7d5,e4d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Brett verbinden").waitForExistence(timeout: 5))
        sleep(1)
        shoot("100-brett-verbinden-menue")
        button(app, "Brett verbinden").tap()
        XCTAssertTrue(app.staticTexts["Suche dein Brett"].waitForExistence(timeout: 4))
        shoot("101-brett-suche")
        waitForStatus(app, "Brett aufstellen", timeout: 20)
        XCTAssertTrue(app.staticTexts["brettanweisung"].exists)
        sleep(1)
        shoot("102-brett-aufstellen")
        waitForStatus(app, "Dein Zug", timeout: 20)
        waitForPiece(app, "d5", "weißer Bauer", timeout: 10)
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Brett trennen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("103-brett-trennen-menue")
        button(app, "Brett trennen").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForNonExistence(timeout: 5))
        play(app, "b1", "c3", "weißer Springer")
        waitForStatus(app, "Dein Zug")
        shoot("104-ohne-brett-weiter")
    }

    /// Online läuft die Uhr beim Aufstellen weiter, darauf weist die App hin. Mit abgebrochener Suche geht es einfach weiter.
    func testSwitchBoardOnline() throws {
        let app = launch("-online", "-herausforderung", "-hell", "-getrennt", "-boardMoves", "b1c3,c3b1,e2e4,e7e5,g1f3")
        openOnline(app)
        XCTAssertTrue(app.buttons["Annehmen"].waitForExistence(timeout: 5))
        app.buttons["Annehmen"].tap()
        waitForStatus(app, "Dein Zug", timeout: 15)
        play(app, "e2", "e4", "weißer Bauer")
        waitForPiece(app, "e5", "schwarzer Bauer", timeout: 10)
        let search = app.staticTexts["Suche dein Brett"]
        for isCancelled in [true, false] {
            button(app, "Mehr").tap()
            XCTAssertTrue(button(app, "Brett verbinden").waitForExistence(timeout: 5))
            button(app, "Brett verbinden").tap()
            XCTAssertTrue(search.waitForExistence(timeout: 4))
            guard isCancelled else { break }
            button(app, "Abbrechen").tap()
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        }
        shoot("105-online-brett-suche")
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Deine Uhr läuft beim Aufstellen weiter'")).firstMatch.exists)
        waitForStatus(app, "Dein Zug", timeout: 2)
        sleep(1)
        shoot("106-online-brett-aufstellen")
        waitForPiece(app, "f3", "weißer Springer", timeout: 20)
        waitForPiece(app, "c6", "schwarzer Springer", timeout: 10)
        shoot("107-online-am-brett")
    }

    func testSwitchBoardWithLargeText() throws {
        let app = launch("-partie", "e2e4,d7d5", "-getrennt", "-boardMoves", "b1c3,c3b1,b1c3,c3b1", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let resume = button(app, "Weiterspielen")
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Brett verbinden").waitForExistence(timeout: 5))
        button(app, "Brett verbinden").tap()
        XCTAssertTrue(app.staticTexts["Suche dein Brett"].waitForExistence(timeout: 4))
        shoot("108-brett-suche-grosse-schrift")
        waitForStatus(app, "Brett aufstellen", timeout: 20)
        sleep(1)
        shoot("109-brett-aufstellen-grosse-schrift")
        // Unterhalb des Bretts ansetzen, dort zieht ein Wisch keine Figur.
        app.staticTexts["Die Partie geht weiter, sobald alles richtig steht."].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
        sleep(1)
        shoot("110-brett-aufstellen-grosse-schrift-unten")
        button(app, "Auf dem Bildschirm weiterspielen").tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
    }

    private func typeElo(_ app: XCUIApplication, _ number: String, screenshot: String? = nil) {
        button(app, "Elo").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + number)
        if let screenshot { shoot(screenshot) }
        app.alerts.buttons["Übernehmen"].tap()
    }

    /// Eine beschädigte Datei fällt auf, statt dass die Partie einfach fehlt.
    func testUnreadableGameIsMentioned() throws {
        let app = launch("-unlesbar")
        XCTAssertTrue(button(app, "Alle").waitForExistence(timeout: 20))
        button(app, "Alle").tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Eine gespeicherte Partie lässt sich nicht öffnen'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        shoot("41-partie-nicht-lesbar")
    }

    /// Erster Start: durch die Einführung bis zur Partiewahl, danach erscheint sie nur noch auf Wunsch.
    func testIntroduction() throws {
        let app = launch("-einfuehrung")
        let titles = ["Spiel am echten Brett", "Gegner, die zu dir passen", "Ein Coach, der mitdenkt", "Aus jeder Partie lernen", "Zu zweit, mit Schachuhr"]
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Intro überspringen"].exists)
        for (index, title) in titles.enumerated() {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
            // Bis der Zug im Bild gespielt ist.
            sleep(3)
            shoot("30-einfuehrung-\(index + 1)")
            // Blättern geht mit dem Knopf und durch Wischen.
            if index.isMultiple(of: 2) { button(app, "Weiter").tap() } else { app.swipeLeft() }
        }
        XCTAssertTrue(app.staticTexts["Richte es dir ein"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("31-einfuehrung-einrichten")
        // Ohne eigenes Zutun passt alles für Gelegenheitsspieler.
        XCTAssertTrue(button(app, "Ab und zu").isSelected)
        XCTAssertTrue(button(app, "Maia 3").isSelected)
        // Wer noch lernt, sieht am Brett auch die Zielfelder, bis er sich anders entscheidet.
        let targets = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Hebst du eine Figur an'")).firstMatch
        button(app, "Ich lerne noch").tap()
        XCTAssertTrue(targets.waitForExistence(timeout: 5))
        button(app, "Ab und zu").tap()
        XCTAssertTrue(targets.waitForNonExistence(timeout: 5))
        // Den Knopf hat auch die Startseite. Wäre ihr Inhalt dahinter nicht ausgeblendet, gäbe es ihn hier doppelt und der Test bräche ab.
        app.buttons["Brett verbinden"].tap()
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].firstMatch.waitForExistence(timeout: 5))
        button(app, "Ich lerne noch").tap()
        XCTAssertEqual(app.switches["Live-Coach"].value as? String, "1")
        sleep(1)
        shoot("32-einfuehrung-eingerichtet")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shoot("33-einfuehrung-engine")
        button(app, "Stockfish").tap()
        // So schwach spielt Stockfish nicht, das steht dann dabei.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Stockfish beginnt")).firstMatch.waitForExistence(timeout: 5))
        app.swipeUp()
        sleep(1)
        shoot("33-einfuehrung-unten")
        // „Fertig“ schließt nur, die Partie beginnt wie sonst auf der Startseite.
        try finishIntro(app)
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        // Engine und Stärke aus der Einführung sind übernommen.
        XCTAssertTrue(button(app, "Elo 1320").exists)
        XCTAssertTrue(app.buttons["Engine, Stockfish"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Brett")
        // „Ich lerne noch“ aus der Einführung hat die Zielfelder eingeschaltet.
        XCTAssertEqual(app.switches["Zielfelder leuchten lassen"].value as? String, "1")
        shoot("34-brettoptionen")
        button(app, "LEDs und Ton testen").tap()
        XCTAssertTrue(button(app, "Test läuft").waitForExistence(timeout: 2))
        XCTAssertTrue(button(app, "LEDs und Ton testen").waitForExistence(timeout: 10))
    }

    /// Hell, mit sehr großer Schrift. Überspringen führt zur Startseite.
    func testSkipIntroduction() throws {
        let app = launch("-einfuehrung", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.staticTexts["Spiel am echten Brett"].waitForExistence(timeout: 20))
        sleep(3)
        shoot("30-hell-gross-einfuehrung")
        for _ in 0..<5 { button(app, "Weiter").tap(); sleep(1) }
        shoot("31-hell-gross-einrichten")
        button(app, "Fertig").tap()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Fertig"].exists)
    }

    /// Hell bei normaler Schrift. Herunterziehen schließt das Fenster nicht, nur der Knopf.
    func testIntroductionLight() throws {
        let app = launch("-einfuehrung", "-hell")
        XCTAssertTrue(app.staticTexts["Spiel am echten Brett"].waitForExistence(timeout: 20))
        for index in 1...5 {
            sleep(3)
            shoot("30-hell-einfuehrung-\(index)")
            button(app, "Weiter").tap()
        }
        sleep(1)
        shoot("31-hell-einrichten")
        let title = app.staticTexts["Richte es dir ein"]
        try title.press(forDuration: 0.1, thenDragTo: mainFinish(app))
        sleep(1)
        XCTAssertTrue(title.exists)
        button(app, "Fertig").tap()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(title.exists)
    }

    /// Nur zum Filmen, siehe „Bewegungen aufnehmen“ in ci.yml: die ganze Einführung im Lesetempo.
    func testIntroMotion() throws {
        let app = launch("-einfuehrung")
        XCTAssertTrue(app.staticTexts["Spiel am echten Brett"].waitForExistence(timeout: 20))
        // Nach dem Start ruckelt der Rechner noch, sonst fehlt die erste Seite im Film.
        sleep(4)
        for index in 0..<5 {
            sleep(4)
            if index.isMultiple(of: 2) { button(app, "Weiter").tap() } else { app.swipeLeft() }
        }
        sleep(2)
        app.buttons["Brett verbinden"].tap()
        sleep(2)
        button(app, "Regelmäßig").tap()
        sleep(2)
        app.swipeUp(velocity: .slow)
        sleep(3)
        app.swipeUp(velocity: .slow)
        sleep(2)
        try finishIntro(app)
        sleep(2)
    }

    /// „Fertig“ steht auf der letzten Seite zweimal, oben rechts klein und unten als Hauptknopf.
    private func mainFinish(_ app: XCUIApplication) throws -> XCUIElement {
        try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == %@", "Fertig")).allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY })
    }

    private func finishIntro(_ app: XCUIApplication) throws {
        try mainFinish(app).tap()
        XCTAssertTrue(app.staticTexts["Richte es dir ein"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
    }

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

    /// Mit Namen heißen die Seiten überall danach, auch in der Liste. Tauschen dreht die Farben.
    func testNamesForTwo() throws {
        let app = launch("-hell")
        XCTAssertTrue(app.buttons["Zu zweit"].waitForExistence(timeout: 20))
        app.buttons["Zu zweit"].tap()
        let own = app.textFields["Dein Name, Weiß"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        own.tap()
        own.typeText("Anna\n")
        let partner = app.textFields["Mitspieler, Schwarz"]
        partner.tap()
        partner.typeText("Ben\n")
        XCTAssertTrue(button(app, "Partie starten, Anna beginnt").waitForExistence(timeout: 5))
        app.buttons["Farben tauschen"].tap()
        XCTAssertTrue(button(app, "Partie starten, Ben beginnt").waitForExistence(timeout: 5))
        sleep(1)
        shoot("63-hell-namen")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Ben ist am Zug")
        play(app, "e2", "e4", "weißer Bauer")
        waitForStatus(app, "Anna ist am Zug", timeout: 5)
        sleep(1)
        shoot("64-hell-namen-partie")
        button(app, "Mehr").tap()
        button(app, "Partie beenden").tap()
        app.alerts.buttons["Anna gibt auf"].tap()
        waitForStatus(app, "Ben gewinnt", timeout: 5)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Ben gegen Anna").waitForExistence(timeout: 5))
        sleep(1)
        shoot("65-hell-namen-startseite")
    }

    /// Alle gemeinsamen Komponenten, dunkel und hell. Zum Ansehen, geprüft wird nur, dass sie erscheinen.
    func testGallery() throws {
        for (name, arguments) in [("dunkel", []), ("hell", ["-hell"])] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-galerie", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
            app.launch()
            XCTAssertTrue(app.staticTexts["Gut gesehen"].waitForExistence(timeout: 20))
            // Der Coach nimmt seine Miene erst kurz nach dem Erscheinen an.
            sleep(1)
            shoot("20-galerie-\(name)")
            app.swipeUp(velocity: .slow)
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(app.switches["Schalter an"].exists)
            shoot("21-galerie-\(name)-unten")
        }
    }
}
