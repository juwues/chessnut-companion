import XCTest

/// Zu zweit an einem iPhone oder Brett.
@MainActor
final class TwoPlayerTests: UITestCase {
    /// Zu zweit auf einem Bildschirm, dann übernimmt der Computer, dann wieder ein Mensch, am Ende die Auswertung für beide.
    func testTwoPlayersAndHandover() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        openTwoPlayer(app)
        XCTAssertTrue(app.buttons["Live-Coach, Aus"].waitForExistence(timeout: 5))
        let limit = app.buttons["Hilfe pro Person, Unbegrenzt"]
        XCTAssertLessThanOrEqual(limit.frame.maxY, button(app, "Partie starten").frame.minY - 16, "Alles soll ohne Rollen zu sehen sein")
        shoot("50-zu-zweit-neue-partie")
        limit.tap()
        XCTAssertTrue(app.staticTexts["Tipps und Meldungen getrennt"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("50b-hilfe-pro-person")
        app.buttons["Unbegrenzt"].tap()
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
        button(app, "Hinweis schließen").tap()

        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "An Computer übergeben").waitForExistence(timeout: 5))
        sleep(1)
        shoot("52-zu-zweit-menue")
        button(app, "An Computer übergeben").tap()
        XCTAssertTrue(button(app, "Übergeben").waitForExistence(timeout: 5))
        sleep(1)
        shoot("53-computer-uebernimmt")
        button(app, "Übergeben").tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
        XCTAssertTrue(app.staticTexts["Computer spielt jetzt Schwarz"].waitForExistence(timeout: 5))
        shoot("53b-uebergeben")
        play(app, "b1", "c3", "weißer Springer")
        waitForStatus(app, "Dein Zug")

        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "An Mensch übergeben").waitForExistence(timeout: 5))
        sleep(1)
        shoot("54-mensch-uebernimmt")
        button(app, "An Mensch übergeben").tap()
        waitForStatus(app, "Weiß ist am Zug", timeout: 5)
        XCTAssertTrue(app.staticTexts["Ihr spielt jetzt zu zweit"].waitForExistence(timeout: 5))
        play(app, "a2", "a3", "weißer Bauer")
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)

        openExits(app)
        button(app, "Remis vereinbaren").tap()
        XCTAssertTrue(app.alerts.buttons["Remis vereinbaren"].waitForExistence(timeout: 5))
        app.alerts.buttons["Weiterspielen"].tap()
        openExits(app)
        sleep(1)
        shoot("55-partie-beenden")
        button(app, "Aufgeben").tap()
        XCTAssertTrue(app.alerts.buttons["Schwarz gibt auf"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("55b-wer-gibt-auf")
        app.alerts.buttons["Schwarz gibt auf"].tap()
        waitForStatus(app, "Weiß gewinnt", timeout: 5)
        sleep(1)
        shoot("56-zu-zweit-ergebnis")

        button(app, "Partie auswerten").tap()
        waitForReview(app)
        // Die Seite gilt für beide.
        XCTAssertTrue(app.staticTexts["Weiß gewinnt"].exists)
        XCTAssertTrue(gamePage(app).exists)
        XCTAssertTrue(app.staticTexts["Schwarz hat nach drei Zügen aufgegeben"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["Schlussstellung"].exists)
        sleep(1)
        shoot("57-auswertung-zu-zweit")
        app.swipeUp()
        sleep(1)
        // Bezeichnung und Wert einer Zeile sind für den Test ein gemeinsames Element.
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Computer ab Zug 2", "Computer ab Zug 2")).firstMatch.exists)
        shoot("59-auswertung-details")
    }

    /// Nebeneinander dreht sich das Brett zu dem, der zieht, gegenüber liegt es still, und jeder hat eigene Werkzeuge. Wird auch gefilmt.
    func testBoardFollowsSeating() throws {
        let app = launch("-partie", "e2e4,e7e5", "-sitzweise", "nebeneinander", "-zeige", "partie")
        let corner = app.descendants(matching: .any)["feld-a1"], far = app.descendants(matching: .any)["feld-h8"]
        func waitForSide(_ side: String) {
            let turned = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { (corner.frame.midY > far.frame.midY) == (side == "Weiß") } }, evaluatedWith: nil)
            wait(for: [turned], timeout: 15)
            sleep(2)
        }
        func choose(_ items: String...) {
            button(app, "Mehr").tap()
            for item in items {
                XCTAssertTrue(button(app, item).waitForExistence(timeout: 5), item)
                button(app, item).tap()
            }
        }
        XCTAssertTrue(corner.waitForExistence(timeout: 20))
        waitForSide("Weiß")
        play(app, "g1", "f3", "weißer Springer")
        waitForSide("Schwarz")
        shoot("62-nebeneinander-schwarz")
        play(app, "b8", "c6", "schwarzer Springer")
        waitForSide("Weiß")
        button(app, "Zurücknehmen").tap()
        waitForSide("Schwarz")

        choose("Ihr sitzt", "Brett dreht sich mit")
        sleep(1)
        shoot("63-nebeneinander-liegt-still")
        play(app, "b8", "c6", "schwarzer Springer")
        sleep(3)
        XCTAssertLessThan(corner.frame.midY, far.frame.midY, "Das Brett bleibt liegen")
        choose("Ihr sitzt", "Brett dreht sich mit")
        waitForSide("Weiß")

        choose("Ihr sitzt", "Gegenüber")
        sleep(2)
        shoot("64-gegenueber")
        let undo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zurücknehmen'"))
        XCTAssertEqual(undo.count, 2, "Jeder hat eigene Werkzeuge")
        play(app, "f1", "b5", "weißer Läufer")
        sleep(3)
        XCTAssertGreaterThan(corner.frame.midY, far.frame.midY, "Gegenüber liegt das Brett still")
        play(app, "d7", "d6", "schwarzer Bauer")
        play(app, "a2", "a3", "weißer Bauer")
        // Der Springer ist jetzt gefesselt. Der Grund steht über dem Brett, bei Schwarz.
        tapSquare(app, "c6")
        let reason = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'dein König im Schach'")).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertLessThan(reason.frame.midY, far.frame.maxY)
        sleep(1)
        shoot("65-gegenueber-geht-nicht")
    }

    /// Das Fazit gilt beiden, im Gespräch sagt Jess „du“. Deshalb fragt erst der Knopf, mit wem.
    func testJessAsksWhomToTalkTo() throws {
        let app = launch("-verlauf", "-zu-zweit", "-zeige", "partiedetails")
        let talk = app.buttons["Mit dem Coach besprechen"]
        XCTAssertTrue(talk.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Zug von Weiß'")).firstMatch.exists)
        talk.tap()
        let black = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Schwarz'")).firstMatch
        XCTAssertTrue(black.waitForExistence(timeout: 5))
        sleep(1)
        shoot("58-mit-wem-spricht-jess")
        black.tap()
        XCTAssertTrue(app.navigationBars["Mit dem Coach"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("58b-jess-spricht-mit-schwarz")
    }

    /// Zu zweit meldet sich der Live-Coach nur auf Wunsch, auch nur für eine Seite, und hält niemanden auf. Hell und mit großer Schrift.
    func testLiveCoachForTwo() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openTwoPlayer(app)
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
        let limit = app.buttons["Hilfe pro Person, Unbegrenzt"]
        for _ in 0..<3 where limit.frame.maxY > button(app, "Partie starten").frame.minY { app.swipeUp(velocity: .slow) }
        limit.tap()
        XCTAssertTrue(app.buttons["Je 1-mal"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("60-hell-hoechstzahl-auswahl")
        app.buttons["Je 1-mal"].tap()
        XCTAssertTrue(app.buttons["Hilfe pro Person, Je 1-mal"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("60-hell-hoechstzahl")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Weiß ist am Zug")
        XCTAssertTrue(button(app, "1 Tipp").exists)
        play(app, "e2", "e4", "weißer Bauer")
        play(app, "d7", "d5", "schwarzer Bauer")
        // Bei großer Schrift bricht der Hinweis um, bleibt aber über den Werkzeugen.
        button(app, "Mehr").tap()
        button(app, "Live-Coach").tap()
        XCTAssertTrue(app.buttons["Für beide"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Für beide"].isEnabled)
        sleep(1)
        shoot("60-hell-coach-in-der-partie")
        app.buttons["Für beide"].tap()
        XCTAssertTrue(app.staticTexts["Live-Coach für beide"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("60-hell-coach-hinweis")
        button(app, "Mehr").tap()
        button(app, "Live-Coach").tap()
        app.buttons["Nur für Weiß"].tap()
        XCTAssertTrue(app.staticTexts["Live-Coach nur für Weiß"].waitForExistence(timeout: 5))
        play(app, "d1", "g4", "weiße Dame")
        XCTAssertTrue(app.buttons["coach-meldung"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Für Weiß, letzte Meldung"].exists)
        sleep(1)
        shoot("61-hell-zu-zweit-live-coach")
        XCTAssertLessThanOrEqual(button(app, "Hinweis schließen").frame.maxY, button(app, "1 Tipp").frame.minY)
        // Schwarz darf trotzdem sofort ziehen.
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        play(app, "c8", "g4", "schwarzer Läufer")
        XCTAssertFalse(app.buttons["coach-meldung"].exists)
    }

    /// Beide ziehen am Brett.
    func testTwoPlayersOnBoard() throws {
        let app = launch("-boardMoves", "e2e4,e7e5,g1f3")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        openTwoPlayer(app)
        button(app, "Partie starten").tap()
        waitForPiece(app, "f3", "weißer Springer", timeout: 20)
        waitForStatus(app, "Schwarz ist am Zug", timeout: 5)
        XCTAssertFalse(app.staticTexts["brettanweisung"].exists)
        sleep(1)
        shoot("62-zu-zweit-am-brett")
    }

    /// Mit Namen heißen die Seiten überall danach, auch in der Liste. Tauschen dreht die Farben.
    func testNamesForTwo() throws {
        let app = launch("-hell")
        openTwoPlayer(app)
        let own = app.textFields["Dein Name, Weiß"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        own.tap()
        own.typeText("Anna\n")
        let partner = app.textFields["Dein Gegenüber, Schwarz"]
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
        resign(app, "Anna gibt auf")
        waitForStatus(app, "Ben gewinnt", timeout: 5)
        // Auch zu zweit freut sich der Coach, und Konfetti fällt.
        shoot("66-hell-sieg-zu-zweit")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Ben gegen Anna").waitForExistence(timeout: 5))
        sleep(1)
        shoot("65-hell-namen-startseite")
    }
}
