import XCTest

/// Einführung beim ersten Start.
@MainActor
final class IntroTests: UITestCase {
    /// Erster Start: durch die Einführung direkt in die erste Partie, mit dem, was eingestellt ist.
    func testIntroduction() throws {
        let app = launch("-einfuehrung")
        let titles = ["Willkommen bei Revanche", "Spiele, wo du magst", "Gegner, die zu dir passen", "Jess, dein Smart Coach", "Zu zweit spielen", "Online spielen mit Lichess"]
        XCTAssertTrue(app.staticTexts[titles[0]].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Intro überspringen"].exists)
        for (index, title) in titles.enumerated() {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
            // Bis das Licht aufgegangen ist und im Bild alles steht.
            sleep(3)
            shoot("30-einfuehrung-\(index + 1)")
            // Anmelden geht gleich hier, muss aber nicht.
            if title == titles.last { XCTAssertTrue(app.buttons["Bei Lichess anmelden"].isHittable) }
            // Blättern geht mit dem Knopf und durch Wischen.
            if index.isMultiple(of: 2) { button(app, "Weiter").tap() } else { app.swipeLeft() }
        }
        XCTAssertTrue(app.staticTexts["Für dein erstes Spiel"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("31-einfuehrung-einrichten")
        // Ohne eigenes Zutun passt alles für Gelegenheitsspieler.
        let level = app.sliders["Wie spielst du bisher?"]
        XCTAssertEqual(level.value as? String, "Ab und zu")
        XCTAssertTrue(button(app, "Maia 3").isSelected)
        // Wer noch lernt, sieht am Brett auch die Zielfelder, bis er sich anders entscheidet.
        level.adjust(toNormalizedSliderPosition: 1)
        XCTAssertEqual(level.value as? String, "Im Verein")
        level.adjust(toNormalizedSliderPosition: 0.67)
        XCTAssertEqual(level.value as? String, "Regelmäßig")
        shoot("32-einfuehrung-regler")
        level.adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(level.value as? String, "Ich lerne noch")
        XCTAssertEqual(app.switches["Live-Coach"].value as? String, "1")
        sleep(1)
        shoot("32-einfuehrung-eingerichtet")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shoot("33-einfuehrung-engine")
        button(app, "Stockfish").tap()
        // So schwach spielt Stockfish nicht, das steht dann dabei.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Stockfish ist auch auf der leichtesten Stufe")).firstMatch.waitForExistence(timeout: 5))
        app.swipeUp()
        sleep(1)
        shoot("33-einfuehrung-unten")
        XCTAssertFalse(app.buttons["Intro überspringen"].exists)
        // Ihr Inhalt dahinter muss ausgeblendet sein.
        XCTAssertFalse(app.buttons["Physisches Brett verbinden"].exists)
        button(app, "Jetzt spielen").tap()
        // Die Partie läuft, ohne Umweg über „Neue Partie“.
        waitForStatus(app, "Dein Zug")
        XCTAssertFalse(app.staticTexts["Für dein erstes Spiel"].exists)
        XCTAssertFalse(app.buttons["Jetzt spielen"].exists)
        sleep(1)
        shoot("35-einfuehrung-erste-partie")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
        connectBoard(app)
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

    /// Wer die Einführung überspringt, erfährt beim ersten Gespräch, wer Jess ist, in der Partie wie in der Auswertung. Danach nicht noch einmal.
    func testJessIsIntroducedOnce() throws {
        let app = launch("-einfuehrung")
        startWithoutIntroduction(app)
        let introduction = app.staticTexts["Hi, ich bin Jess, dein Coach"]
        button(app, "Tipp").tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        XCTAssertTrue(introduction.exists)
        sleep(1)
        shoot("36-jess-in-der-partie")
        button(app, "Schließen").tap()
        XCTAssertTrue(introduction.waitForNonExistence(timeout: 5))
        button(app, "Tipp").tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 30))
        XCTAssertFalse(introduction.exists)
        // Von vorn, diesmal schweigt Jess bis zur Auswertung.
        app.terminate()
        app.launch()
        startWithoutIntroduction(app)
        play(app, "e2", "e4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 5)
        button(app, "Partie auswerten").tap()
        waitForReview(app)
        let greeting = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Hi, ich bin Jess, dein Coach.'")).firstMatch
        XCTAssertTrue(greeting.exists)
        sleep(1)
        shoot("36-jess-in-der-auswertung")
        // Nach einem einzigen Zug ist nichts aufgefallen, also bietet Jess auch kein Gespräch an.
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Mir ist kein Zug aufgefallen'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Mit Jess besprechen"].exists)
        XCTAssertLessThan(app.buttons["Vollständige Analyse"].frame.maxY, app.frame.maxY - 40, "Die Hauptaktion soll ohne Rollen zu sehen sein")
        openFullAnalysis(app)
        XCTAssertTrue(app.buttons["Nächster Zug"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        waitForReview(app)
        XCTAssertFalse(greeting.exists)
    }

    private func startWithoutIntroduction(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Intro überspringen"].waitForExistence(timeout: 20))
        app.buttons["Intro überspringen"].tap()
        // Solange das Fenster ausblendet, fängt es Berührungen noch ab.
        XCTAssertTrue(app.buttons["Intro überspringen"].waitForNonExistence(timeout: 5))
        sleep(1)
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        waitForStatus(app, "Dein Zug")
    }

    /// Hell, mit sehr großer Schrift. Schließen führt zur Startseite.
    func testSkipIntroduction() throws {
        let app = launch("-einfuehrung", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.staticTexts["Willkommen bei Revanche"].waitForExistence(timeout: 20))
        sleep(3)
        shoot("30-hell-gross-einfuehrung")
        for index in 2...7 {
            button(app, "Weiter").tap()
            sleep(1)
            shoot(index == 7 ? "31-hell-gross-einrichten" : "30-hell-gross-einfuehrung-\(index)")
        }
        // „Fertig“ schließt nur, auch ohne zu spielen. Es steht oben und bei so großer Schrift noch einmal am Ende der Seite.
        for _ in 0..<5 { app.swipeUp() }
        sleep(1)
        shoot("31-hell-gross-einrichten-unten")
        let done = app.buttons.matching(NSPredicate(format: "label == 'Fertig'")).allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertEqual(done.count, 2)
        done.last?.tap()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Jetzt spielen"].exists)
    }

    /// Hell bei normaler Schrift. Herunterziehen schließt das Fenster nicht, nur der Knopf.
    func testIntroductionLight() throws {
        let app = launch("-einfuehrung", "-hell")
        XCTAssertTrue(app.staticTexts["Willkommen bei Revanche"].waitForExistence(timeout: 20))
        for index in 1...6 {
            sleep(3)
            shoot("30-hell-einfuehrung-\(index)")
            button(app, "Weiter").tap()
        }
        sleep(1)
        shoot("31-hell-einrichten")
        let title = app.staticTexts["Für dein erstes Spiel"]
        title.press(forDuration: 0.1, thenDragTo: button(app, "Jetzt spielen"))
        sleep(1)
        XCTAssertTrue(title.exists)
        app.buttons["Fertig"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertFalse(title.exists)
    }
}
