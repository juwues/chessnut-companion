import XCTest

/// Partien über Lichess, der Gegner ist eine Attrappe.
@MainActor
final class OnlineTests: UITestCase {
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
        XCTAssertTrue(app.staticTexts["Warten auf ben"].waitForExistence(timeout: 5))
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
        button(app, "Große Schachuhr").tap()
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
        // Sonst läge die Zugfolge halb unter den Werkzeugen.
        XCTAssertFalse(lastMove(app, "Springer nach f6").exists)
        shoot("77-online-remis")
        app.buttons["Annehmen"].tap()
        waitForStatus(app, "Remis", timeout: 10)
        XCTAssertTrue(button(app, "Revanche gegen anna_b").exists)
        shoot("78-online-ergebnis")
        button(app, "Partie auswerten").tap()
        waitForReview(app)
        sleep(1)
        shoot("79-online-auswertung")
        // Die Partie ist vorbei: Von hier geht es nicht zu ihr zurück, sondern zur Startseite.
        app.buttons["Schließen"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'anna_b' AND label CONTAINS 'Remis'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        waitForReview(app)
        XCTAssertFalse(app.buttons["Schließen"].exists)
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "In Lichess öffnen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("79b-partiedetails-menue")
        button(app, "Partie löschen").tap()
        XCTAssertTrue(app.navigationBars["Partiedetails"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sie verschwindet nur aus dieser App. Bei Lichess bleibt sie erhalten."].waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        shoot("79c-partie-geloescht")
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

    /// Zufallsgegner suchen, abbrechen, noch einmal suchen, Partie verlassen, fortsetzen und aufgeben.
    func testOnlineAgainstAStranger() throws {
        let app = launch("-online", "-herausforderung", "-hell")
        openOnline(app)
        XCTAssertTrue(app.staticTexts["paul_c4 fordert dich heraus"].waitForExistence(timeout: 5))
        app.buttons["Zufall"].tap()
        sleep(1)
        shoot("80-online-zufallsgegner")
        button(app, "Gegner suchen").tap()
        XCTAssertTrue(app.staticTexts["Gegner wird gesucht"].waitForExistence(timeout: 5))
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

    /// Bei Lichess gespielte Partien ansehen, ältere nachladen, eine auswerten.
    func testEvaluateLichessGame() throws {
        var app = launch("-online")
        openGames(app)
        loadGames(app, from: "Von Lichess", shot: "94-partien-laden")
        let question = app.staticTexts["Welche Partie möchtest du auswerten?"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        sleep(1)
        shoot("95-partien-von-lichess")
        let older = app.buttons["Ältere Partien anzeigen"]
        reveal(older, in: app, swipes: 8)
        sleep(1)
        shoot("96-partien-von-lichess-unten")
        older.tap()
        XCTAssertTrue(older.waitForNonExistence(timeout: 20))
        // Nur bis zum Anfang: Ein Wisch darüber hinaus schließt das Fenster.
        for _ in 0..<12 where !question.isHittable { app.swipeDown() }
        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'anna_b' AND label CONTAINS '17 Züge'"))
        try XCTUnwrap(newest.allElementsBoundByIndex.first { $0.isHittable }).tap()
        waitForReview(app)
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

    /// Bei Chess.com genügt der Name. Ein falscher wird gleich gemeldet, der richtige gilt weiter, bis man ihn trennt.
    func testEvaluateChessComGame() throws {
        var app = launch()
        openGames(app)
        loadGames(app, from: "Von Chess.com", shot: "100-partien-importieren")
        let field = app.textFields["Name bei Chess.com"], search = app.buttons["Partien suchen"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(search.isEnabled)
        sleep(1)
        shoot("101-chesscom-name")
        field.tap()
        field.typeText("springer")
        search.tap()
        let unknown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Unter diesem Namen'")).firstMatch
        XCTAssertTrue(unknown.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(unknown.frame.minY, field.frame.maxY, "Der Fehler steht beim Feld")
        shoot("102-chesscom-name-unbekannt")
        // Der Tipp setzt die Marke irgendwo ins Wort, deshalb erst ans Ende.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText("_64")
        search.tap()
        let question = app.staticTexts["Welche Partie möchtest du auswerten?"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        sleep(1)
        shoot("103-partien-von-chesscom")
        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mila_K' AND label CONTAINS '17 Züge'"))
        try XCTUnwrap(newest.allElementsBoundByIndex.first { $0.isHittable }).tap()
        waitForReview(app)
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "In Chess.com öffnen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("104-chesscom-partiedetails")
        button(app, "Partie löschen").tap()
        XCTAssertTrue(app.staticTexts["Sie verschwindet nur aus dieser App. Bei Chess.com bleibt sie erhalten."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Partien"].waitForExistence(timeout: 5))
        loadGames(app, from: "Von Chess.com")
        XCTAssertTrue(question.waitForExistence(timeout: 20), "der Name ist gemerkt")
        app.buttons["Schließen"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        openPlatforms(app)
        let disconnect = app.buttons["Chess.com trennen"]
        reveal(disconnect, in: app)
        XCTAssertTrue(app.staticTexts["Verbunden als Springer_64"].exists)
        sleep(1)
        shoot("105-einstellungen-chesscom")
        disconnect.tap()
        XCTAssertTrue(app.buttons["Chess.com verbinden"].waitForExistence(timeout: 5))
        app.terminate()

        app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openPlatforms(app)
        let connect = app.buttons["Chess.com verbinden"]
        reveal(connect, in: app, swipes: 8)
        sleep(1)
        shoot("106-hell-einstellungen-chesscom")
        connect.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)
        shoot("107-hell-chesscom-name")
    }

    private func openPlatforms(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
    }

    private func openGames(_ app: XCUIApplication) {
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        let all = app.buttons["Alle"]
        for _ in 0..<4 where !all.exists || all.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        all.tap()
        XCTAssertTrue(app.buttons["Importieren"].waitForExistence(timeout: 5))
    }
}
