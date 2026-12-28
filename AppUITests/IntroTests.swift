import XCTest

/// Einführung beim ersten Start.
@MainActor
final class IntroTests: UITestCase {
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
        XCTAssertTrue(app.staticTexts["Für dein erstes Spiel"].waitForExistence(timeout: 5))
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
        // Zuletzt das Brett. Wer keins hat, lässt den Schritt aus.
        button(app, "Weiter").tap()
        XCTAssertTrue(app.staticTexts["Hast du ein physisches Brett?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Ohne Brett weiter"].exists)
        // Den Knopf hat mit vollem Namen auch die Startseite. Ihr Inhalt dahinter muss ausgeblendet sein.
        XCTAssertFalse(app.buttons["Physisches Brett verbinden"].exists)
        sleep(1)
        shoot("35-einfuehrung-brett")
        connectBoard(app)
        XCTAssertTrue(app.staticTexts["Dein Brett ist verbunden"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("35-einfuehrung-brett-verbunden")
        XCTAssertFalse(app.buttons["Ohne Brett weiter"].exists)
        // „Fertig“ schließt nur, die Partie beginnt wie sonst auf der Startseite.
        finishIntro(app)
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        // Engine und Stärke aus der Einführung sind übernommen.
        XCTAssertTrue(button(app, "Elo 1320").exists)
        XCTAssertTrue(app.buttons["Engine, Stockfish"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Physisches Brett")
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
        button(app, "Weiter").tap()
        sleep(1)
        shoot("35-hell-gross-brett")
        app.buttons["Ohne Brett weiter"].tap()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Ohne Brett weiter"].exists)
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
        let title = app.staticTexts["Für dein erstes Spiel"]
        title.press(forDuration: 0.1, thenDragTo: button(app, "Weiter"))
        sleep(1)
        XCTAssertTrue(title.exists)
        button(app, "Weiter").tap()
        sleep(1)
        shoot("35-hell-brett")
        app.buttons["Ohne Brett weiter"].tap()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(title.exists)
    }
}
