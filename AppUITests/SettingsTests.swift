import XCTest

/// Einstellungen, Zugang zum Coach und gemeinsame Bausteine.
@MainActor
final class SettingsTests: UITestCase {
    /// Die Vorliebe steht in den Einstellungen, „Neue Partie“ übernimmt sie.
    func testSettingsAndStockfish() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Ansagen").exists)
        XCTAssertEqual(app.switches["Klänge"].value as? String, "1")
        shoot("11-einstellungen")
        openSettingsPage(app, "Bluetooth-Schachbrett")
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].exists)
        shoot("11-einstellungen-brett")
        app.navigationBars.buttons.firstMatch.tap()
        openSettingsPage(app, "Computer-Gegner")
        XCTAssertTrue(button(app, "Tempo").waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Maia-Modell").exists)
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Exakter'")).firstMatch.tap()
        XCTAssertTrue(button(app, "Maia-Modell").waitForNonExistence(timeout: 5))
        shoot("12-einstellungen-gegner")
        app.navigationBars.buttons.firstMatch.tap()
        openSettingsPage(app, "Coach Jess")
        XCTAssertTrue(app.staticTexts["Erweiterte Intelligenz"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Live-Coach"].exists)
        XCTAssertFalse(app.buttons["Verbinden"].isEnabled)
        shoot("12-einstellungen-coach")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Spielweise, Exakter"].exists)
        shoot("13-stockfish")
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        shoot("14-gegen-stockfish")
    }

    /// Laden wie im App Store: Der Knopf zeigt den Fortschritt und bricht ab. Die Attrappe lädt das große Modell nie zu Ende.
    func testModelDownload() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Computer-Gegner")
        let large = app.buttons["Modell Groß laden"], cancel = app.buttons["Laden von Modell Groß abbrechen"]
        XCTAssertFalse(large.exists, "Angeboten wird erst, was gewählt ist")
        chooseModel(app, "Groß")
        XCTAssertTrue(large.waitForExistence(timeout: 5))
        shoot("12-modelle")
        large.tap()
        burst("12-modelle-laden")
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let loading = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '63 Prozent'"), object: cancel)
        XCTAssertEqual(XCTWaiter.wait(for: [loading], timeout: 30), .completed)
        shoot("12-modelle-fortschritt")
        cancel.tap()
        XCTAssertTrue(large.waitForExistence(timeout: 5), "Nach dem Abbrechen lässt es sich neu laden")
        chooseModel(app, "Mittel")
        app.buttons["Modell Mittel laden"].tap()
        let delete = app.buttons["Modell Mittel löschen"]
        XCTAssertTrue(delete.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Laden von Modell Mittel abbrechen"].exists)
        shoot("12-modelle-fertig")
        reveal(delete, in: app)
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 5))
        // Es war der Standard, danach gilt wieder das kleine, und nichts wird von selbst angeboten.
        XCTAssertFalse(app.buttons["Modell Mittel laden"].exists)
    }

    private func chooseModel(_ app: XCUIApplication, _ name: String) {
        let row = button(app, "Maia-Modell"), item = button(app, name)
        // Erst rollen: Bei sehr großer Schrift gibt es die Zeile vorher noch gar nicht.
        reveal(row, in: app, swipes: 8, velocity: .slow)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    /// Scheitert der Download, steht das da. Hell und mit sehr großer Schrift passt der Knopf unter den Text.
    func testModelDownloadFails() throws {
        let app = launch("-ohne-netz", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Computer-Gegner")
        chooseModel(app, "Mittel")
        let load = app.buttons["Modell Mittel laden"]
        reveal(load, in: app, swipes: 8, velocity: .slow)
        load.tap()
        XCTAssertTrue(app.buttons["Laden von Modell Mittel abbrechen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("12-hell-modelle-laden")
        XCTAssertTrue(app.buttons["Modell Mittel erneut laden"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Laden hat nicht geklappt"].exists)
        sleep(1)
        shoot("12-hell-modelle-gescheitert")
    }

    /// Die Logos stehen wie jedes andere Symbol davor, und die App gibt sich nicht als Teil der Plattformen aus.
    func testPlatforms() throws {
        let app = launch()
        openProfile(app)
        let note = app.staticTexts["Diese App ist unabhängig und gehört weder zu Lichess noch zu Chess.com."]
        reveal(note, in: app)
        XCTAssertTrue(note.exists)
        XCTAssertTrue(app.staticTexts["Online-Konten"].exists)
        XCTAssertTrue(app.buttons["Bei Lichess anmelden"].isHittable)
        shoot("12-einstellungen-plattformen")
    }

    /// Der volle Wortlaut liegt der App bei, auch der lange zu ONNX Runtime.
    func testLicenses() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Lizenzen")
        XCTAssertTrue(app.staticTexts["Version, 0.2 (1)"].exists)
        shoot("92-lizenzen")
        for (part, text) in [("Diese App", "GNU GENERAL PUBLIC LICENSE Version 3, 29 June 2007"), ("Maia-3", "GNU AFFERO GENERAL PUBLIC LICENSE Version 3, 19 November 2007"),
                             ("Bestandteile von ONNX Runtime", "THIRD PARTY SOFTWARE NOTICES AND INFORMATION"), ("ChessKit", "MIT License")] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", part)).firstMatch
            reveal(row, in: app)
            row.tap()
            XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5), part)
            XCTAssertTrue(app.links["Quelltext ansehen"].exists || app.buttons["Quelltext ansehen"].exists, part)
            shoot("93-lizenz-\(part)")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Lizenzen"].waitForExistence(timeout: 5))
        }
        let marks = app.staticTexts["Marken"]
        reveal(marks, in: app, swipes: 6)
        XCTAssertTrue(marks.exists)
        shoot("92-lizenzen-marken")
    }

    /// Mit Schlüssel zeigt die Coach-Seite nur die Verbindung und das Trennen, kein Modell zur Wahl.
    func testClaudeConnected() throws {
        let app = launch("-schluessel", "-hell")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach Jess")
        XCTAssertTrue(app.staticTexts["Erweiterte Intelligenz"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Trennen"].isHittable)
        XCTAssertFalse(app.staticTexts["Claude im Coach"].exists)
        shoot("46-coach-verbunden")
        // Jess stellt sich oben vor. Der Schalter ändert nur den Satz darunter.
        let greeting = app.staticTexts["Hi, ich bin Jess und kann dich coachen"]
        XCTAssertTrue(greeting.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'In der Partie klingt das'")).firstMatch.exists)
        let live = app.switches["Live-Coach"].switches.firstMatch
        (live.exists ? live : app.switches["Live-Coach"]).tap()
        XCTAssertTrue(app.staticTexts["In der Partie warte ich, bis du mich fragst. Nach der Partie gehe ich sie gern mit dir durch."].waitForExistence(timeout: 5))
        XCTAssertTrue(greeting.exists)
        sleep(1)
        shoot("46-coach-wartet")
    }

    /// Antippen bringt nur Jess in Bewegung. Die Seite bleibt, wie sie ist, und danach bedienbar.
    func testJessSurprises() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach Jess")
        let greeting = app.staticTexts["Hi, ich bin Jess und kann dich coachen"], place = greeting.frame
        for number in 1...4 {
            tapJess(app)
            usleep(1_200_000)
            shoot("47-jess-ueberraschung-\(number)")
            sleep(5)
        }
        XCTAssertEqual(greeting.frame, place)
        let live = app.switches["Live-Coach"].switches.firstMatch
        (live.exists ? live : app.switches["Live-Coach"]).tap()
        XCTAssertTrue(app.staticTexts["In der Partie warte ich, bis du mich fragst. Nach der Partie gehe ich sie gern mit dir durch."].waitForExistence(timeout: 5))
    }

    /// Bei sehr großer Schrift bricht die Begrüßung neben Jess um, ohne dass etwas abgeschnitten wird.
    func testCoachPageWithLargeType() throws {
        let app = launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach Jess")
        let greeting = app.staticTexts["Hi, ich bin Jess und kann dich coachen"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(greeting.frame.maxX, app.frame.maxX)
        sleep(1)
        shoot("46-coach-grosse-schrift")
    }

    /// Ein Einladungscode genügt. Ohne Zustimmung und mit falschem Code bleibt der Coach getrennt.
    func testInvitationCode() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach Jess")
        let field = app.textFields["Einladungscode"], connect = app.buttons["Verbinden"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("sprinter")
        XCTAssertTrue(connect.isHittable, "Die Tastatur verdeckt den Knopf nicht")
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
            // Zwei Knöpfe heißen so. Ohne firstMatch gilt keiner als erreichbar, und der Test rollt an allem vorbei.
            let action = app.buttons["Hauptaktion"].firstMatch
            for _ in 0..<5 where !action.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(app.descendants(matching: .any)["Jess schreibt"].exists)
            sleep(1)
            shoot("20-galerie-\(name)-zuege")
            // Ein Bild mit der Hauptaktion, eins mit den übrigen Knöpfen, gesperrt und wartend.
            for (last, shot) in [("Nebenaktion wartet", "gesperrt"), ("Startbalken wartet", "gesperrt-klein")] {
                let waiting = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", last)).firstMatch
                for _ in 0..<4 where !waiting.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(waiting.isHittable)
                XCTAssertFalse(waiting.isEnabled)
                sleep(1)
                shoot("20-galerie-\(name)-\(shot)")
            }
            let captured = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'Bauerneinheiten Vorsprung'")).firstMatch
            for _ in 0..<6 where !captured.isHittable { app.swipeDown(velocity: .slow) }
            XCTAssertTrue(captured.isHittable)
            sleep(1)
            shoot("20-galerie-\(name)-geschlagene")
            app.swipeUp(velocity: .slow)
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(app.switches["Schalter an"].exists)
            shoot("21-galerie-\(name)-unten")
            for _ in 0..<3 { app.swipeUp() }
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Zu zweit, vom Brett importiert, Ergebnis offen'")).firstMatch.exists)
            sleep(1)
            shoot("22-galerie-\(name)-partien")
        }
    }
}
