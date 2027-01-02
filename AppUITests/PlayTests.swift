import XCTest

/// Partien gegen den Computer, mit Tipp, Live-Coach und Rückblick danach.
@MainActor
final class PlayTests: UITestCase {
    /// Partie gegen Maia auf dem Bildschirm: Zug, Antwort, Tipp, Zurücknehmen, Aufgeben.
    func testPlayMaiaOnScreen() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        // Die letzte Partie ist beendet, also zeigt das Brett den Anfang der nächsten.
        XCTAssertTrue(app.descendants(matching: .any)["Grundstellung"].exists)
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
        // Schwarz unten und wieder zurück.
        let corner = app.descendants(matching: .any)["feld-a1"], home = corner.frame
        for isBack in [false, true] {
            button(app, "Mehr").tap()
            button(app, "Brett drehen").tap()
            let turned = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { (corner.frame == home) == isBack } }, evaluatedWith: nil)
            wait(for: [turned], timeout: 5)
        }
        // Das Menü schließt sich beim Wählen, erst der Hinweis zeigt, dass es geklappt hat.
        button(app, "Mehr").tap()
        app.buttons["Live-Coach"].tap()
        let notice = app.staticTexts["Live-Coach aus"], hintButton = button(app, "Tipp"), board = corner.frame
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        sleep(1)
        shoot("03b-live-coach-aus")
        XCTAssertLessThanOrEqual(notice.frame.maxY, hintButton.frame.minY)
        XCTAssertEqual(corner.frame, board, "Für den Hinweis rückt nichts")
        button(app, "Mehr").tap()
        app.buttons["Live-Coach"].tap()
        let isOn = app.staticTexts["Live-Coach an"]
        XCTAssertTrue(isOn.waitForExistence(timeout: 5))
        isOn.tap()
        XCTAssertTrue(isOn.waitForNonExistence(timeout: 5), "Antippen räumt den Hinweis weg")
        // Ansagen geht auch ohne Brett.
        button(app, "Mehr").tap()
        button(app, "Ansagen").tap()
        button(app, "Züge und Coach").tap()
        let spoken = app.staticTexts["Ansagen: Züge und Coach"]
        XCTAssertTrue(spoken.waitForExistence(timeout: 5))
        sleep(1)
        shoot("03c-ansagen-an")
        XCTAssertTrue(spoken.waitForNonExistence(timeout: 20))
        hintButton.tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        button(app, "Mehr verraten").tap()
        XCTAssertTrue(button(app, "Zug zeigen").waitForExistence(timeout: 5))
        button(app, "Zug zeigen").tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-3"].waitForExistence(timeout: 10))
        sleep(1)
        assertBoardAndCoachAreVisible(app, last: app.descendants(matching: .any)["coach-nachricht-3"])
        shoot("04-tipp")
        button(app, "Hinweis schließen").tap()
        button(app, "Zurücknehmen").tap()
        waitForPiece(app, "e2", "weißer Bauer")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        resign(app)
        waitForStatus(app, "Verloren", timeout: 5)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Du hast nach'")).firstMatch.exists)
        assertNextStepsAreVisible(app, rematch: "Revanche mit Schwarz")
        sleep(1)
        shoot("05-ergebnis")
    }

    /// Partie nach zehn Zügen: unterbrechen und weiterspielen, Remis abgelehnt und angenommen.
    func testWaysOutOfTheGame() throws {
        // Weiß hat früh die Dame verloren, der Computer steht klar besser.
        var app = launch("-partie", "e2e4,e7e5,d1h5,b8c6,h5f7,e8f7,d2d3,d7d6,b1c3,g8f6,a2a3,a7a6,h2h3,h7h6,f1e2,f8e7,g1f3,h8e8,e1g1,f7g8")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        // Vom Rand gewischt führt nichts mehr versehentlich hinaus.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.4)))
        sleep(1)
        XCTAssertTrue(app.navigationBars.buttons["Beenden"].exists)
        shoot("05b-partie-mit-beenden")
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Ansagen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("05j-mehr-menue")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        sleep(1)
        openExits(app)
        sleep(1)
        shoot("05c-beenden-menue")
        button(app, "Später weiterspielen").tap()
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["Letzte Stellung"].exists)
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")

        offerDraw(app, shot: "05d-remis-anbieten")
        XCTAssertTrue(app.staticTexts["Dein Gegner lehnt ab"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("05e-remis-abgelehnt")
        openExits(app)
        XCTAssertFalse(button(app, "Remis anbieten").isEnabled, "In derselben Stellung bliebe es dabei")
        button(app, "Aufgeben").tap()
        XCTAssertTrue(app.alerts.buttons["Weiterspielen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("05f-aufgeben")
        app.alerts.buttons["Weiterspielen"].tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
        app.terminate()

        // Gleiche Stellung auf beiden Seiten.
        app = launch("-hell", "-partie", "e2e4,e7e5,g1f3,b8c6,f1c4,f8c5,d2d3,g8f6,b1c3,d7d6,h2h3,h7h6,a2a3,a7a6,e1g1,e8g8,f1e1,f8e8,c1e3,c8e6")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        openExits(app)
        sleep(1)
        shoot("05g-hell-beenden-menue")
        button(app, "Remis anbieten").tap()
        app.alerts.buttons["Remis anbieten"].tap()
        waitForStatus(app, "Remis", timeout: 20)
        XCTAssertTrue(app.staticTexts["Der Computer hat dein Remis nach zehn Zügen angenommen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars.buttons["Beenden"].exists)
        sleep(1)
        shoot("05h-hell-remis")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
    }

    private func offerDraw(_ app: XCUIApplication, shot: String) {
        openExits(app)
        button(app, "Remis anbieten").tap()
        XCTAssertTrue(app.alerts.buttons["Remis anbieten"].waitForExistence(timeout: 5))
        sleep(1)
        shoot(shot)
        app.alerts.buttons["Remis anbieten"].tap()
    }

    func testWaysOutWithLargeType() throws {
        let app = launch("-partie", "e2e4,d7d5", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let onward = button(app, "Weiterspielen")
        XCTAssertTrue(onward.waitForExistence(timeout: 20))
        reveal(onward, in: app)
        onward.tap()
        waitForStatus(app, "Dein Zug")
        openExits(app)
        sleep(1)
        shoot("05i-beenden-grosse-schrift")
        XCTAssertFalse(button(app, "Remis anbieten").isEnabled)
    }

    /// Der Gegner hat schon gezogen: Der Hinweis lässt sich noch nachholen, auch samt Zurücknehmen. Danach geht er von selbst.
    func testMissedCoachMessage() throws {
        let app = launch("-partie", "e2e4,d7d5")
        let resume = button(app, "Weiterspielen")
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        waitForStatus(app, "Dein Zug")
        play(app, "d1", "g4", "weiße Dame")
        let missed = button(app, "Verpassten Hinweis ansehen")
        XCTAssertTrue(missed.waitForExistence(timeout: 60))
        waitForStatus(app, "Dein Zug", timeout: 5)
        sleep(1)
        shoot("22b-live-coach-verpasst")
        missed.tap()
        waitForStatus(app, "Vor dem Gegnerzug", timeout: 5)
        waitForPiece(app, "g4", "weiße Dame")
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("22c-live-coach-nachgeholt")
        XCTAssertLessThanOrEqual(button(app, "Zug zurücknehmen").frame.maxY, button(app, "Tipp").frame.minY)
        button(app, "Zug zurücknehmen").tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
        waitForPiece(app, "d1", "weiße Dame")
        waitForPiece(app, "d5", "schwarzer Bauer")

        play(app, "f1", "a6", "weißer Läufer")
        XCTAssertTrue(missed.waitForExistence(timeout: 60))
        XCTAssertTrue(missed.waitForNonExistence(timeout: 30), "Beim Überlegen soll er nicht stehen bleiben")
        waitForStatus(app, "Dein Zug", timeout: 2)

        // Bei sehr großer Schrift teilen sich Pfeil und Kreuz eine Zeile.
        let large = launch("-partie", "e2e4,d7d5", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        button(large, "Weiterspielen").tap()
        waitForStatus(large, "Dein Zug")
        play(large, "d1", "g4", "weiße Dame")
        let nudge = large.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        large.swipeUp()
        shoot("22d-hell-meldung-grosse-schrift")
        button(large, "Hinweis schließen").tap()
        XCTAssertTrue(nudge.waitForNonExistence(timeout: 5))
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
        let corner = app.descendants(matching: .any)["feld-a8"]
        XCTAssertGreaterThanOrEqual(corner.frame.minY, app.navigationBars.firstMatch.frame.maxY - 1)
        let size = corner.frame.width
        XCTAssertLessThanOrEqual(button(app, "Zug zurücknehmen").frame.maxY, button(app, "Tipp").frame.minY)
        // Zurücknehmen bietet jetzt der Coach an, nicht noch einmal die Leiste.
        XCTAssertTrue(app.buttons["Zug zurücknehmen"].exists)
        XCTAssertTrue(app.buttons["Zurücknehmen"].waitForNonExistence(timeout: 2))
        XCTAssertEqual(button(app, "Tipp").frame, hint, "Die anderen Werkzeuge bleiben, wo sie sind")
        button(app, "Was wäre besser?").tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-2"].waitForExistence(timeout: 5))
        // Gezeigt wird die Stellung vor dem Zug.
        waitForPiece(app, "d1", "weiße Dame")
        sleep(1)
        XCTAssertEqual(corner.frame.width, size, accuracy: 0.5, "Mehr Text macht das Brett nicht noch kleiner")
        XCTAssertGreaterThanOrEqual(corner.frame.minY, app.navigationBars.firstMatch.frame.maxY - 1)
        shoot("24-live-coach-besser")
        button(app, "Zug zurücknehmen").tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d1", "weiße Dame")
        XCTAssertFalse(app.descendants(matching: .any)["coach-nachricht-1"].exists)
        // Zum neuen Zug sagt Jess noch etwas, ohne dass die Partie darauf wartet.
        tapSquare(app, "e4")
        tapSquare(app, "d5")
        let remark = app.descendants(matching: .any)["coach-bemerkung-1"]
        XCTAssertTrue(remark.waitForExistence(timeout: 30))
        shoot("24b-live-coach-bemerkung")
        waitForStatus(app, "Dein Zug")
        // Zum Gegenzug kommt womöglich ein zweiter Satz.
        sleep(4)
        XCTAssertTrue(remark.exists, "Sie bleibt bis zum nächsten eigenen Zug")
        XCTAssertLessThanOrEqual(remark.frame.maxY, button(app, "Tipp").frame.minY)
        shoot("24c-live-coach-bemerkung-danach")
        play(app, "b1", "c3", "weißer Springer")
        XCTAssertTrue(remark.waitForNonExistence(timeout: 5))
    }

    /// Mit größerer Schrift passt die Bemerkung nicht mehr neben das große Brett. Gelesen und geschlossen bekommt es den Platz zurück, die Partie bleibt, wo sie ist.
    func testCloseRemark() throws {
        let app = launch("-hell", "-partie", "e2e4,d7d5", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL")
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        let corner = app.descendants(matching: .any)["feld-a8"]
        let wide = corner.frame.width
        tapSquare(app, "d1")
        tapSquare(app, "g4")
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        nudge.tap()
        // Mit dem Text rücken die Knöpfe an ihren Platz.
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        sleep(1)
        button(app, "Zug zurücknehmen").tap()
        waitForPiece(app, "d1", "weiße Dame")
        tapSquare(app, "e4")
        tapSquare(app, "d5")
        let remark = app.descendants(matching: .any)["coach-bemerkung-1"]
        XCTAssertTrue(remark.waitForExistence(timeout: 30))
        waitForStatus(app, "Dein Zug")
        // Zum Gegenzug kommt womöglich ein zweiter Satz.
        _ = app.descendants(matching: .any)["coach-bemerkung-2"].waitForExistence(timeout: 10)
        sleep(1)
        shoot("24d-hell-bemerkung-grosse-schrift")
        XCTAssertLessThan(corner.frame.width, wide)
        button(app, "Hinweis schließen").tap()
        XCTAssertTrue(remark.waitForNonExistence(timeout: 5))
        sleep(1)
        shoot("24e-hell-bemerkung-geschlossen")
        XCTAssertEqual(corner.frame.width, wide, accuracy: 0.5)
        waitForStatus(app, "Dein Zug", timeout: 2)
    }

    /// Der beste Zug sieht nach Figurenverlust aus: Der Springer schlägt auf e5, wo ihn der Bauer nehmen kann. Nach dem Tipp darf man daran zweifeln.
    /// Die Stellung ist eindeutig, auch wenn der Rechner nur wenige Züge tief kommt.
    func testHintAnswersTheDoubt() throws {
        for (name, arguments) in [("dunkel", []), ("hell-gross", ["-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])] {
            let app = launch(["-partie", "e2e4,e7e5,g1f3,f7f6,f1c4,h7h6"] + arguments)
            let resume = button(app, "Weiterspielen")
            XCTAssertTrue(resume.waitForExistence(timeout: 20))
            resume.tap()
            waitForStatus(app, "Dein Zug")
            button(app, "Tipp").tap()
            for step in ["Mehr verraten", "Zug zeigen"] {
                let next = button(app, step)
                XCTAssertTrue(next.waitForExistence(timeout: 30))
                reveal(next, in: app, above: button(app, "Tipp"), velocity: .slow)
                next.tap()
            }
            let doubt = button(app, "Und wenn er zurückschlägt?"), answer = app.descendants(matching: .any)["coach-nachricht-4"]
            XCTAssertTrue(doubt.waitForExistence(timeout: 30))
            sleep(1)
            shoot("26-\(name)-tipp-einwand")
            reveal(doubt, in: app, above: button(app, "Tipp"), velocity: .slow)
            doubt.tap()
            XCTAssertTrue(answer.waitForExistence(timeout: 5))
            XCTAssertTrue(answer.label.contains("mit der Dame auf h5 Schach"), answer.label)
            sleep(1)
            shoot("26-\(name)-tipp-einwand-antwort")
            // Auf dem kleinsten iPhone passt neben dem Brett nur noch die Antwort. Bei sehr großer Schrift reicht der Platz auch dafür nicht.
            XCTAssertFalse(app.descendants(matching: .any)["coach-nachricht-1"].exists)
            if name == "dunkel" { assertBoardAndCoachAreVisible(app, last: answer) }
            app.terminate()
        }
    }

    /// Wer weiterfragt, behält das Brett im Bild: Ältere Nachrichten weichen, die Werkzeuge bleiben stehen. Zum Ansehen, dunkel und hell.
    func testLongTalkKeepsTheBoard() throws {
        for (name, arguments) in [("dunkel", []), ("hell", ["-hell"])] {
            // Nach g4 steht das Matt fest. So gibt es beide Fragen, egal welchen besseren Zug die Engine findet.
            let app = launch(["-partie", "f2f3,e7e5"] + arguments)
            let resume = button(app, "Weiterspielen")
            XCTAssertTrue(resume.waitForExistence(timeout: 20))
            resume.tap()
            waitForStatus(app, "Dein Zug")
            tapSquare(app, "g2")
            tapSquare(app, "g4")
            XCTAssertTrue(app.buttons["coach-meldung"].waitForExistence(timeout: 30))
            app.buttons["coach-meldung"].tap()
            let hint = button(app, "Tipp")
            for (index, question) in ["Wie macht er das?", "Und was wäre besser?"].enumerated() {
                XCTAssertTrue(button(app, question).waitForExistence(timeout: 10))
                button(app, question).tap()
                XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-\(index + 2)"].waitForExistence(timeout: 5))
            }
            sleep(1)
            shoot("25-\(name)-werkzeuge-1")
            assertBoardAndCoachAreVisible(app, last: button(app, "Zug zurücknehmen"))
            let newest = app.descendants(matching: .any)["coach-nachricht-3"], place = hint.frame
            newest.swipeUp(velocity: .slow)
            sleep(1)
            shoot("25-\(name)-werkzeuge-2")
            XCTAssertEqual(hint.frame, place, "Die Werkzeuge rollen nicht mit")
            XCTAssertTrue(hint.isHittable)
        }
    }

    /// Das ganze Brett steht unter der Kopfleiste, und bis zum Ende dessen, was der Coach sagt oder anbietet, verdeckt nichts etwas.
    private func assertBoardAndCoachAreVisible(_ app: XCUIApplication, last: XCUIElement, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any)["feld-a8"].frame.minY, app.navigationBars.firstMatch.frame.maxY - 1, line: line)
        XCTAssertLessThanOrEqual(last.frame.maxY, button(app, "Tipp").frame.minY, line: line)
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
        choosePlayStyle(app, "Exakter")
        XCTAssertTrue(button(app, "Elo 1320").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["„Exakter“ geht erst ab Elo 1320. Dein Gegner wird dadurch stärker."].exists)
        shoot("37-staerke-angesagt")
        choosePlayStyle(app, "Menschlicher")
        XCTAssertTrue(button(app, "Elo 837").waitForExistence(timeout: 5))
        choosePlayStyle(app, "Exakter")
        typeElo(app, "900", screenshot: "36-elo-eingeben")
        XCTAssertTrue(app.staticTexts["Unter 1320 geht es nur mit „Menschlicher“."].waitForExistence(timeout: 5))
        shoot("37-elo-angepasst")
    }

    private func choosePlayStyle(_ app: XCUIApplication, _ name: String) {
        let row = button(app, "Spielweise")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let item = button(app, "\(name), mit")
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        XCTAssertTrue(app.buttons["Spielweise, \(name)"].waitForExistence(timeout: 5))
    }

    private func typeElo(_ app: XCUIApplication, _ number: String, screenshot: String? = nil) {
        button(app, "Elo").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + number)
        if let screenshot { shoot(screenshot) }
        // Der Simulator blendet die Tastatur nach dem Tippen manchmal kurz aus. Das Fenster rutscht dann unter dem Finger weg.
        let confirm = app.alerts.buttons["Übernehmen"]
        for _ in 0..<3 where confirm.exists {
            confirm.tap()
            _ = confirm.waitForNonExistence(timeout: 2)
        }
    }

    /// Ein Wechsel beim Start gilt nur für diese Partie, die Vorliebe bleibt.
    func testEngineForOneGame() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.buttons["Spielweise, Menschlicher"].waitForExistence(timeout: 5))
        choosePlayStyle(app, "Exakter")
        shoot("47-engine-fuer-diese-partie")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        app.navigationBars.buttons.firstMatch.tap()
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.buttons["Spielweise, Menschlicher"].waitForExistence(timeout: 5))
    }

    /// Dritter Sieg in Folge: Frage zur Stärke, Vorsatz mit Bilanz, Erinnerung in der Revanche, Schnitt und Eröffnung in der Auswertung.
    func testProgressAfterTheGame() throws {
        let app = launch("-verlauf", "-partie", "e2e4,e7e5,f1c4,b8c6,d1h5,g8f6")
        winWithMate(app)
        XCTAssertTrue(app.staticTexts["Dein Vorsatz"].waitForExistence(timeout: 5))
        shoot("130-nach-der-partie")
        // Die Auswertung läuft von selbst.
        let balance = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'In dieser Partie hast du kein Matt zugelassen. In den vier Partien davor'")).firstMatch
        XCTAssertTrue(balance.waitForExistence(timeout: 90))
        app.swipeUp()
        sleep(1)
        shoot("131-vorsatz-mit-bilanz")
        button(app, "Ja, etwas schwerer").tap()
        let reply = app.staticTexts["Abgemacht. Der Computer spielt jetzt auf dieser Stufe: Hobbyspieler, Elo 1600."]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertLessThanOrEqual(reply.frame.maxY, app.frame.maxY)
        shoot("132-staerke-vereinbart")
        let rematch = button(app, "Revanche mit Schwarz")
        for _ in 0..<3 where !rematch.isHittable { app.swipeDown(velocity: .slow) }
        rematch.tap()
        waitForStatus(app, "Dein Zug")
        // Der Computer hat schon gezogen, also gibt es etwas zu sichern.
        interruptGame(app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mattangriff ab Zug 3'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where row.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        sleep(1)
        shoot("134-partien-wiedererkennen")
        row.tap()
        XCTAssertTrue(app.staticTexts["Züge im Vergleich"].waitForExistence(timeout: 90))
        sleep(1)
        shoot("135-eigener-schnitt-1")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shoot("135-eigener-schnitt-2")
    }

    /// Eine Figur, die wegen des Königs nicht darf, bleibt nicht stumm liegen.
    func testForbiddenMoveOnScreen() throws {
        let app = launch("-partie", "e2e4,e7e5,f2f4,d8h4")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Schach, dein Zug")
        tapSquare(app, "e1")
        tapSquare(app, "f2")
        XCTAssertTrue(app.staticTexts["Auf f2 wäre dein König im Schach"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Die Dame auf h4 bedroht das Feld."].exists)
        sleep(1)
        shoot("161-zug-geht-nicht-koenig")
        tapSquare(app, "h2")
        let stuck = app.staticTexts["Dein König bleibt so im Schach"]
        XCTAssertTrue(stuck.waitForExistence(timeout: 5))
        shoot("161-zug-geht-nicht-figur")
        // Der erlaubte Zug räumt den Hinweis weg.
        play(app, "g2", "g3", "weißer Bauer")
        XCTAssertTrue(stuck.waitForNonExistence(timeout: 2))
    }

    /// Nach dem Ende bleibt das Ergebnis stehen, auch wenn am Brett schon abgeräumt wird.
    func testResultOnBoard() throws {
        let moves = "e2e4,e7e5,f1c4,b8c6,d1h5,g8f6"
        let app = launch("-hell", "-verlauf", "-partie", moves, "-boardMoves", moves + ",h5f7,a2a5,b2b5,c2c5")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Gewonnen")
        XCTAssertTrue(app.staticTexts["Du hast in vier Zügen mattgesetzt"].exists)
        assertNextStepsAreVisible(app, rematch: "Revanche mit Schwarz")
        sleep(7)
        waitForStatus(app, "Gewonnen", timeout: 1)
        XCTAssertFalse(app.staticTexts["brettanweisung"].exists)
        shoot("138-hell-ergebnis-am-brett-1")
        app.swipeUp()
        sleep(1)
        shoot("138-hell-ergebnis-am-brett-2")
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

        // Wer ihn kennt, räumt ihn gleich weg.
        let again = launch("-verlauf", "-zeige", "partie", "-hell")
        XCTAssertTrue(again.staticTexts["Dein Vorsatz"].waitForExistence(timeout: 20))
        button(again, "Hinweis schließen").tap()
        XCTAssertTrue(again.staticTexts["Dein Vorsatz"].waitForNonExistence(timeout: 5))
        sleep(1)
        shoot("133b-hell-erinnerung-geschlossen")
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
        waitForReview(app)
        sleep(1)
        for step in 1...3 {
            app.swipeUp()
            sleep(1)
            shoot("137-hell-schnitt-\(step)")
        }
    }

    /// Auswerten oder noch einmal spielen: Beides steht ohne Rollen da.
    private func assertNextStepsAreVisible(_ app: XCUIApplication, rematch title: String) {
        let evaluate = button(app, "Partie auswerten"), rematch = button(app, title)
        XCTAssertTrue(rematch.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(evaluate.isHittable && rematch.isHittable)
        XCTAssertLessThan(evaluate.frame.maxY, rematch.frame.minY)
        XCTAssertLessThan(rematch.frame.maxY, app.frame.maxY - 34)
    }

    private func winWithMate(_ app: XCUIApplication) {
        let resume = button(app, "Weiterspielen")
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "h5")
        tapSquare(app, "f7")
        // Erst wirkt der Zug, dann kippt der König, dann steht das Ergebnis da.
        waitForStatus(app, "Gewonnen", timeout: 12)
    }
}
