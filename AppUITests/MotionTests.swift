import XCTest

/// Nur für Filme. Läuft einzeln und mit laufender Aufnahme.
@MainActor
final class MotionTests: UITestCase {
    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Seitenwechsel mit Knöpfen in der Kopfleiste, dann der Rundgang mit dem Coach.
    func testMotion() throws {
        let app = launch("-partie", "e2e4,d7d5")
        openReview(app)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        openReview(app)
        app.buttons["Mit dem Coach besprechen"].tap()
        let next = app.buttons["Nächstes Highlight"], back = app.buttons["Vorheriges Highlight"], card = app.buttons["karte"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for button in [next, next, back, card, next, back] {
            sleep(2)
            button.tap()
        }
        let better = betterQuestion(app)
        for _ in 0..<5 where !better.waitForExistence(timeout: 2) && next.exists { next.tap() }
        // Vielleicht lag die einzige kleine Verbesserung schon davor, das kann von Auswertung zu Auswertung wechseln.
        for _ in 0..<5 where !better.waitForExistence(timeout: 2) && back.exists { back.tap() }
        if !better.exists { goToRefinement(app) }
        better.tap()
        sleep(2)
        // Eine Frage, deren Antwort erst geladen wird: denkende Blase, dann Text.
        let point = app.buttons["Worauf kommt es jetzt an?"]
        if next.exists { next.tap(); sleep(2) }
        // Unter der Leiste gilt die Frage noch als antippbar, der Tipp träfe aber „Zum Abschluss“.
        if point.exists, point.frame.maxY < back.frame.minY {
            for _ in 0..<3 where point.frame.minX < 0 { secondQuestion(app).swipeRight() }
            point.tap()
            sleep(3)
        }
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
        resign(app)
        XCTAssertTrue(button(app, "Partie auswerten").waitForExistence(timeout: 5))
        sleep(1)
        button(app, "Partie auswerten").tap()
        sleep(2)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Analyse durchblättern, einen anderen Zug ausprobieren, auf der Zeitlinie mit Pfeil, Tipp und Wischen wandern, zurück, dann Coach fragen.
    func testAnalysisMotion() throws {
        let app = launch("-ausgewertet", "-zeige", "analyse", "-zug", "13")
        let next = app.buttons["Nächster Zug"], back = app.buttons["Vorheriger Zug"], close = app.buttons["Schließen"], other = alternative(app)
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        sleep(3)
        for button in [back, next] { button.tap(); sleep(2) }
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        other.tap()
        let steps = app.buttons.matching(NSPredicate(format: "label MATCHES '.+, (Du|Gegner)(, Schach)?'"))
        XCTAssertTrue(steps.element(boundBy: 2).waitForExistence(timeout: 30))
        sleep(3)
        for button in [next, next, back] { button.tap(); sleep(1) }
        steps.element(boundBy: 2).tap()
        sleep(1)
        // Langsam über zwei Züge zurück, dann mit Schwung nach vorn.
        let line = steps.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        line.press(forDuration: 0.05, thenDragTo: line.withOffset(CGVector(dx: 240, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(2)
        steps.element(boundBy: 1).swipeLeft()
        sleep(2)
        close.tap()
        sleep(2)
        app.buttons["Coach fragen"].tap()
        sleep(2)
        let better = betterQuestion(app)
        if better.exists { better.tap(); sleep(2) }
        close.tap()
        sleep(1)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Jess groß und klein, jede Miene, beim Überlegen auch die Blicke, zuletzt ein Wechsel mitten im anderen.
    func testCoachMotion() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-galerie", "-hell", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        let next = app.buttons["Nächste Miene"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        for pause: UInt32 in [2, 5, 2, 2, 2, 2] {
            next.tap()
            sleep(pause)
        }
        next.doubleTap()
        sleep(2)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Auf der eigenen Seite regt sich Jess erst von selbst, dann kommt jede Überraschung einmal.
    func testLivelyJess() throws {
        let app = launch("-hell")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        openSettingsPage(app, "Coach")
        sleep(28)
        for _ in 0..<4 {
            tapJess(app)
            sleep(8)
        }
        // Mitten in einer Regung oder Überraschung: Ein zweiter Tipp stört nicht.
        tapJess(app)
        sleep(1)
        tapJess(app)
        sleep(7)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Partie starten, der Coach meldet sich, erklärt und schließt, sagt etwas zum neuen Zug, Brett hin und zurück drehen, aufgeben, Revanche.
    func testGameMotion() throws {
        let app = launch("-partie", "e2e4,d7d5")
        button(app, "Weiterspielen").tap()
        // Jede Abfrage hält die App kurz an. Im Film soll sich das Brett ungestört aufrichten.
        sleep(2)
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d1")
        tapSquare(app, "g4")
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 30))
        sleep(2)
        nudge.tap()
        sleep(2)
        button(app, "Was wäre besser?").tap()
        sleep(2)
        button(app, "Zug zurücknehmen").tap()
        sleep(2)
        tapSquare(app, "e4")
        tapSquare(app, "d5")
        XCTAssertTrue(app.descendants(matching: .any)["coach-bemerkung-1"].waitForExistence(timeout: 30))
        waitForStatus(app, "Dein Zug")
        sleep(3)
        button(app, "Tipp").tap()
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 30))
        sleep(2)
        button(app, "Hinweis schließen").tap()
        sleep(2)
        for _ in 0..<2 {
            button(app, "Mehr").tap()
            button(app, "Brett drehen").tap()
            sleep(2)
        }
        resign(app)
        XCTAssertTrue(button(app, "Revanche").waitForExistence(timeout: 5))
        sleep(2)
        button(app, "Revanche").tap()
        waitForStatus(app, "Dein Zug")
        interruptGame(app)
        sleep(2)
        // Die Revanche läuft noch, daneben steht der kleine Weg zu einer neuen Partie.
        button(app, "Computer").tap()
        sleep(2)
        button(app, "Partie starten").tap()
        sleep(3)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Weiterspielen mit demselben Brett, Matt mit kippendem König, Revanche, eine neue Partie, zuletzt eine Umwandlung.
    /// Ohne Abfragen zwischendurch, jede hält die App kurz an.
    func testKeyMoments() throws {
        var app = launch("-partie", "e2e4,e7e5,f1c4,b8c6,d1h5,g8f6")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        sleep(2)
        button(app, "Weiterspielen").tap()
        sleep(3)
        tapSquare(app, "h5")
        tapSquare(app, "f7")
        sleep(10)
        button(app, "Revanche").tap()
        sleep(4)
        // Vor dem ersten eigenen Zug führt der Pfeil zurück, danach „Beenden“.
        if button(app, "Beenden").exists { interruptGame(app) } else { app.navigationBars.buttons.firstMatch.tap() }
        sleep(2)
        let new = button(app, "Computer").exists ? button(app, "Computer") : button(app, "Neue Partie")
        new.tap()
        sleep(2)
        button(app, "Partie starten").tap()
        sleep(4)

        app = launch("-partie", "a2a4,b7b5,a4b5,a7a6,b5a6,g7g6,a6a7,g6g5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        sleep(3)
        tapSquare(app, "a7")
        tapSquare(app, "b8")
        XCTAssertTrue(app.buttons["Dame"].waitForExistence(timeout: 5))
        app.buttons["Dame"].tap()
        sleep(5)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Nach dem Start bringt ein Licht Brett und Name hervor, dann kommt der Rest, und „Verbinden“ fährt auf sein Zeichen zusammen.
    /// Dasselbe hell, mit offener Partie, nach der Einführung und mit einem Tipp mittendrin. Zurück aus einer anderen Seite und
    /// aus dem Hintergrund steht es gleich so da, auch wenn man mitten im Auftritt geht.
    func testAppStart() throws {
        let app = launch("-app-start")
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 20))
        sleep(5)
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].isHittable)
        button(app, "Neue Partie").tap()
        sleep(2)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(3)

        let second = launch("-app-start", "-hell")
        XCTAssertTrue(button(second, "Neue Partie").waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        sleep(2)
        second.activate()
        sleep(3)

        let light = launch("-app-start", "-hell", "-partie", "e2e4,e7e5,g1f3,d7d6")
        XCTAssertTrue(button(light, "Weiterspielen").waitForExistence(timeout: 20))
        sleep(5)

        let first = launch("-app-start", "-einfuehrung")
        XCTAssertTrue(first.buttons["Intro überspringen"].waitForExistence(timeout: 20))
        sleep(1)
        first.buttons["Intro überspringen"].tap()
        sleep(5)
        XCTAssertTrue(button(first, "Neue Partie").isHittable)

        let hasty = launch("-app-start", "-hell")
        for _ in 0..<6 { hasty.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap() }
        sleep(4)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Am echten Brett wechselt die Überschrift, während der Coach sich meldet, erklärt und schließt. Danach flach und in 3D, drehen, trennen.
    func testBoardMotion() throws {
        var app = launch("-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 40))
        sleep(2)
        nudge.tap()
        XCTAssertTrue(button(app, "Zug zurücknehmen").waitForExistence(timeout: 5))
        sleep(3)
        button(app, "Hinweis schließen").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 20))
        sleep(3)
        for item in ["Brett flach zeigen", "Brett in 3D zeigen", "Brett drehen", "Brett drehen", "Zum Bildschirm wechseln"] {
            button(app, "Mehr").tap()
            button(app, item).tap()
            sleep(2)
        }

        // Eröffnet der Gegner, kommt der Satz unter der Überschrift erst mit seinem Zug dazu.
        app = launch("-boardMoves", "e7e5")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Deine Farbe").waitForExistence(timeout: 5))
        button(app, "Deine Farbe").tap()
        XCTAssertTrue(app.buttons["Schwarz"].waitForExistence(timeout: 5))
        app.buttons["Schwarz"].tap()
        button(app, "Partie starten").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        sleep(3)
    }

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: Aufgabe öffnen, Fehlversuch, Hinweis, lösen, nächste Aufgabe, Lösung zeigen lassen.
    func testExerciseMotion() throws {
        let app = launch("-falle")
        openReview(app)
        app.buttons["Mit dem Coach besprechen"].tap()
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

    /// Nur zum Filmen, siehe scripts/ui-tests.sh: die ganze Einführung im Lesetempo.
    func testIntroMotion() throws {
        let app = launch("-einfuehrung", "-getrennt")
        XCTAssertTrue(welcome(app).waitForExistence(timeout: 20))
        // Nach dem Start ruckelt der Rechner noch, sonst fehlt die erste Seite im Film.
        sleep(4)
        for index in 0..<6 {
            sleep(4)
            if index.isMultiple(of: 2) { button(app, "Weiter").tap() } else { app.swipeLeft() }
        }
        sleep(2)
        app.sliders["Wie spielst du bisher?"].adjust(toNormalizedSliderPosition: 0.67)
        sleep(2)
        app.swipeUp(velocity: .slow)
        sleep(3)
        app.swipeUp(velocity: .slow)
        sleep(2)
        button(app, "Jetzt spielen").tap()
        sleep(3)
    }
}
