import XCTest

/// Mit simuliertem Brett: ziehen, verbinden, trennen, Partien importieren.
@MainActor
final class BoardTests: UITestCase {
    /// Zug kommt vom Brett, der Gegnerzug leuchtet und wird angesagt.
    func testPlayOnBoard() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["Stellung auf deinem Brett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("06-start-verbunden")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
        button(app, "Partie starten").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        waitForStatus(app, "Gegner hat gezogen", timeout: 2)
        sleep(1)
        shoot("07-brett-leuchtet")
    }

    /// Neue Partie gegen den Computer mit den Figuren, die schon auf dem Brett stehen. Schwarz ist am Zug, der Nutzer spielt Schwarz.
    func testStartFromBoardPosition() throws {
        let app = startWithPosition("Neue Partie", "r4rk1/pp3ppp/2p5/3pP3/3P4/2N5/PP3PPP/R4RK1", "-boardMoves", "f7f6")
        let color = app.buttons.matching(NSPredicate(format: "label IN {'Deine Farbe, Weiß', 'Deine Farbe, Schwarz'}")).firstMatch
        XCTAssertTrue(app.staticTexts["Wer ist am Zug?"].exists)
        XCTAssertFalse(app.buttons["Stellung umdrehen"].exists)
        sleep(1)
        shoot("140-stellung-gegen-computer")
        let start = button(app, "Ab hier starten")
        XCTAssertLessThanOrEqual(color.frame.maxY, start.frame.minY, "Alles soll ohne Rollen zu sehen sein")
        // Wechselt deine Farbe, dreht sich das Brett mit.
        let sides = color.label.hasSuffix("Weiß") ? ["Weiß", "Schwarz"] : ["Schwarz", "Weiß"]
        XCTAssertTrue(boardShowing(app, sides[0]).exists)
        color.tap()
        // Der Eintrag im Menü liegt über der gleichnamigen Auswahl darüber.
        let items = app.buttons.matching(NSPredicate(format: "label == %@", sides[1]))
        XCTAssertTrue(items.element(boundBy: 1).waitForExistence(timeout: 5))
        items.allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(boardShowing(app, sides[1]).waitForExistence(timeout: 5))

        // Wer die Farbe schon davor wählt, findet sie hier wieder.
        app.buttons["Schließen"].tap()
        XCTAssertTrue(app.navigationBars["Aufstellung"].waitForNonExistence(timeout: 5))
        button(app, "Deine Farbe").tap()
        XCTAssertTrue(app.buttons["Schwarz"].waitForExistence(timeout: 5))
        app.buttons["Schwarz"].tap()
        XCTAssertTrue(app.buttons["Deine Farbe, Schwarz"].waitForExistence(timeout: 5))
        app.buttons["Mit Brettstellung weiter"].tap()
        XCTAssertTrue(boardShowing(app, "Schwarz").waitForExistence(timeout: 5))
        XCTAssertEqual(color.label, "Deine Farbe, Schwarz")
        app.buttons["Schwarz"].tap()
        XCTAssertTrue(button(app, "Ab hier starten, Du beginnst mit Schwarz").waitForExistence(timeout: 5))
        sleep(1)
        shoot("141-stellung-schwarz-am-zug")
        start.tap()
        waitForPiece(app, "f6", "schwarzer Bauer", timeout: 10)
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        waitForStatus(app, "Gegner hat gezogen", timeout: 2)
        sleep(1)
        shoot("142-partie-ab-stellung")
    }

    func testStartForTwoFromBoardPosition() throws {
        let app = startWithPosition("Zu zweit", "r4rk1/pp3ppp/2p5/3pP3/3P4/2N5/PP3PPP/R4RK1")
        app.buttons["Schwarz"].tap()
        XCTAssertTrue(button(app, "Ab hier starten, Schwarz beginnt").waitForExistence(timeout: 5))
        sleep(1)
        shoot("143-stellung-zu-zweit")
        // Wer abbricht, ist wieder bei der Vorbereitung.
        app.buttons["Schließen"].tap()
        XCTAssertTrue(app.navigationBars["Aufstellung"].waitForNonExistence(timeout: 5))
        button(app, "Mit Grundstellung starten").tap()
        waitForPiece(app, "e2", "weißer Bauer", timeout: 10)
    }

    /// Passt etwas nicht, steht da, was am Brett zu ändern ist.
    func testBoardPositionThatCannotBePlayed() throws {
        let app = startWithPosition("Zu zweit", "P3k3/8/8/8/8/8/3q4/4K3", "-hell")
        XCTAssertTrue(app.staticTexts["stellungsproblem"].waitForExistence(timeout: 5))
        XCTAssertFalse(button(app, "Ab hier starten").isEnabled)
        sleep(1)
        shoot("144-hell-stellung-passt-nicht")
        XCTAssertFalse(app.buttons["Stellung umdrehen"].exists, "Umgedreht stünde der Bauer immer noch am Rand")
    }

    /// Lassen die Bauern offen, von welcher Seite Weiß spielt, sagt es der Nutzer.
    func testTurnUnclearBoardPosition() throws {
        let app = startWithPosition("Zu zweit", "4k3/8/2p5/8/8/5P2/4K3/7R")
        let turn = app.buttons["Stellung umdrehen"]
        XCTAssertTrue(turn.waitForExistence(timeout: 5))
        sleep(1)
        shoot("147-stellung-richtung-offen")
        turn.tap()
        button(app, "Ab hier starten").tap()
        waitForPiece(app, "c6", "weißer Bauer", timeout: 10)
    }

    func testBoardPositionWithLargeText() throws {
        let app = startWithPosition("Zu zweit", "4k3/8/8/8/8/8/3q4/4K3", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let reason = app.staticTexts["Weiß steht im Schach und ist deshalb am Zug."]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(reason.frame.maxY, button(app, "Ab hier starten").frame.minY, "Die Frage soll ohne Rollen zu sehen sein")
        sleep(1)
        shoot("145-stellung-grosse-schrift")
    }

    /// Startet eine Partie, während auf dem Brett schon eine andere Stellung steht.
    private func startWithPosition(_ way: String, _ arguments: String...) -> XCUIApplication {
        let app = launch(["-brettstellung"] + arguments)
        let board = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Stellung auf deinem'")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 20), "Das Brett ist nicht verbunden")
        if way == "Zu zweit" { openTwoPlayer(app) } else { button(app, way).tap() }
        let position = app.buttons["Mit Brettstellung weiter"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Mit Grundstellung starten").exists)
        sleep(1)
        shoot("148-wahl-\(way == "Zu zweit" ? "zu-zweit" : "gegen-computer")")
        if way == "Neue Partie" {
            XCTAssertLessThanOrEqual(app.switches["Live-Coach"].frame.maxY, button(app, "Mit Grundstellung starten").frame.minY, "Alles soll ohne Rollen zu sehen sein")
        }
        position.tap()
        XCTAssertTrue(app.navigationBars["Aufstellung"].waitForExistence(timeout: 5))
        return app
    }

    private func boardShowing(_ app: XCUIApplication, _ bottom: String) -> XCUIElement {
        app.descendants(matching: .any)["Stellung auf deinem Bluetooth-Schachbrett, \(bottom) unten"]
    }

    /// Am Brett steht groß, was zu tun ist, und die Lösung eines Tipps leuchtet dort.
    func testHintOnBoard() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        button(app, "Ansagen").tap()
        XCTAssertTrue(app.buttons["Nur Züge"].waitForExistence(timeout: 5))
        for choice in ["Nichts", "Nur Jess", "Züge und Jess"] { XCTAssertTrue(app.buttons[choice].exists, choice) }
        sleep(1)
        shoot("115-am-brett-ansagen")
        app.buttons["Nur Jess"].tap()
        XCTAssertTrue(app.buttons["Nur Jess"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ansagen: nur Jess"].waitForExistence(timeout: 5))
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
        button(app, "Hinweis schließen").tap()
        XCTAssertTrue(lit.waitForNonExistence(timeout: 5))
    }

    /// Geht ein Zug am Brett nicht, steht der Grund groß da.
    func testForbiddenMoveOnBoard() throws {
        // Nach dem Schach der Dame weicht der König auf ein Feld aus, das sie auch bedroht.
        let moves = "e2e4,e7e5,f2f4,d8h4"
        for (arguments, name) in [([], "dunkel"), (["-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"], "hell-grosse-schrift")] {
            let app = launch(["-partie", moves, "-boardMoves", moves + ",e1f2"] + arguments)
            XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
            button(app, "Weiterspielen").tap()
            let reason = app.staticTexts.matching(NSPredicate(format: "identifier == 'brettanweisung' AND label == 'Auf f2 wäre dein König im Schach'")).firstMatch
            XCTAssertTrue(reason.waitForExistence(timeout: 30))
            XCTAssertTrue(app.staticTexts["Die Dame auf h4 bedroht das Feld. Stell den König zurück auf e1."].exists)
            sleep(1)
            shoot("160-\(name)-zug-geht-nicht-am-brett")
            app.terminate()
        }
    }

    /// Dg4 kommt vom Brett: Der Coach meldet sich auch neben der großen Überschrift.
    func testLiveCoachOnBoard() throws {
        let app = launch("-hell", "-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 40))
        shoot("113-am-brett-coach-meldung")
        nudge.tap()
        XCTAssertTrue(button(app, "Was wäre besser?").waitForExistence(timeout: 5))
        sleep(1)
        shoot("114-am-brett-coach-offen")
        XCTAssertLessThanOrEqual(button(app, "Zug zurücknehmen").frame.maxY, button(app, "Tipp").frame.minY)
    }

    /// Zieht der Gegner, während die Meldung des Coachs noch steht, wird die Überschrift länger. Die Meldung bleibt trotzdem, wo sie ist. Das Antippen prüft `testLiveCoachOnBoard`.
    func testCoachMessageStaysInPlace() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let nudge = app.buttons["coach-meldung"]
        XCTAssertTrue(nudge.waitForExistence(timeout: 40))
        // Erst wenn sie steht.
        sleep(1)
        let place = nudge.frame.minY
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("113b-am-brett-gegner-zieht")
        XCTAssertEqual(nudge.frame.minY, place, accuracy: 1)
    }

    /// Am Brett bleibt der Hinweis, bis der Gegnerzug nachgezogen ist. Geöffnet zeigt der Bildschirm noch einmal die Stellung davor.
    func testMissedCoachMessageOnBoard() throws {
        let app = launch("-hell", "-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5,d1g4")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        let task = app.staticTexts["brettanweisung"]
        let missed = button(app, "Verpassten Hinweis ansehen")
        XCTAssertTrue(missed.waitForExistence(timeout: 60))
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        sleep(1)
        shoot("113c-am-brett-hinweis-verpasst")
        missed.tap()
        waitForStatus(app, "Vor dem Gegnerzug", timeout: 5)
        waitForPiece(app, "g4", "weiße Dame")
        XCTAssertTrue(app.staticTexts["Dein Zug war: Dame nach g4"].exists)
        XCTAssertFalse(task.exists, "Beim Ansehen gibt es am Brett nichts zu tun")
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-1"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("113d-am-brett-hinweis-nachgeholt")
        button(app, "Hinweis schließen").tap()
        XCTAssertTrue(task.waitForExistence(timeout: 5), "Danach ist wieder der Gegnerzug dran")
        XCTAssertTrue(missed.waitForNonExistence(timeout: 5))
    }

    /// Mitten in der Partie ein Brett verbinden, aufbauen, dort ziehen, wieder trennen und auf dem Bildschirm weiterspielen.
    func testSwitchBoardDuringTheGame() throws {
        let app = launch("-partie", "e2e4,d7d5", "-getrennt", "-boardMoves", "b1c3,c3b1,e2e4,d7d5,e4d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Zum Bluetooth-Schachbrett wechseln").waitForExistence(timeout: 5))
        sleep(1)
        shoot("100-brett-verbinden-menue")
        button(app, "Zum Bluetooth-Schachbrett wechseln").tap()
        XCTAssertTrue(app.staticTexts["Brett wird gesucht"].waitForExistence(timeout: 4))
        sleep(1)
        shoot("101-brett-suche")
        // Die Bestätigung „ist verbunden“ schließt sich nach 1,5 Sekunden, auf langsamen Rechnern zu kurz für einen Test.
        waitForStatus(app, "Brett aufstellen", timeout: 20)
        XCTAssertTrue(app.staticTexts["brettanweisung"].exists)
        sleep(1)
        shoot("102-brett-aufstellen")
        // „Dein Zug“ steht nur kurz da, dann folgt schon der Zug am Brett. Erst die Antwort des Gegners bleibt stehen.
        waitForStatus(app, "Gegner hat gezogen")
        XCTAssertTrue(app.staticTexts["brettanweisung"].exists)
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Zum Bildschirm wechseln").waitForExistence(timeout: 5))
        sleep(1)
        shoot("103-brett-trennen-menue")
        button(app, "Zum Bildschirm wechseln").tap()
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
        let search = app.staticTexts["Brett wird gesucht"]
        for isCancelled in [true, false] {
            button(app, "Mehr").tap()
            XCTAssertTrue(button(app, "Zum Bluetooth-Schachbrett wechseln").waitForExistence(timeout: 5))
            button(app, "Zum Bluetooth-Schachbrett wechseln").tap()
            // Die Suche dauert hier 8 Sekunden, ein Blick des Tests bei GitHub bis zu 3.
            XCTAssertTrue(search.waitForExistence(timeout: 7))
            guard isCancelled else { break }
            app.navigationBars["Bluetooth-Schachbrett"].buttons["Schließen"].tap()
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(app.staticTexts["Die App sucht es über Bluetooth. Danach stellst du die Figuren auf, deine Uhr läuft dabei weiter."].exists)
        sleep(1)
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
        XCTAssertTrue(button(app, "Zum Bluetooth-Schachbrett wechseln").waitForExistence(timeout: 5))
        button(app, "Zum Bluetooth-Schachbrett wechseln").tap()
        XCTAssertTrue(app.staticTexts["Brett wird gesucht"].waitForExistence(timeout: 4))
        sleep(1)
        shoot("108-brett-suche-grosse-schrift")
        waitForStatus(app, "Brett aufstellen", timeout: 20)
        sleep(1)
        shoot("109-brett-aufstellen-grosse-schrift")
        // Unterhalb des Bretts ansetzen, dort zieht ein Wisch keine Figur.
        app.staticTexts["Die Partie geht weiter, sobald alles richtig steht."].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
        sleep(1)
        shoot("110-brett-aufstellen-grosse-schrift-unten")
        button(app, "Zum Bildschirm wechseln").tap()
        waitForStatus(app, "Dein Zug", timeout: 5)
        // Vom Brett ist nichts mehr übrig: keine Anweisung, keine leuchtenden Felder, und unter „Mehr“ steht der Weg dorthin.
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForNonExistence(timeout: 5))
        sleep(1)
        shoot("110b-ohne-aufstellen-auf-dem-bildschirm")
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Zum Bluetooth-Schachbrett wechseln").waitForExistence(timeout: 5))
    }

    /// Am echten Brett zeigt auch die App es in 3D. Dort lässt sich genauso ziehen, und die Wahl der Ansicht bleibt.
    func testBoardViewDuringTheGame() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "e2e4,d7d5")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        waitForStatus(app, "Dein Zug")
        let corner = app.descendants(matching: .any)["feld-a1"], far = app.descendants(matching: .any)["feld-a8"]
        /// Flach liegen die Felder einer Linie genau übereinander.
        func isFlat() -> Bool { abs(corner.frame.midX - far.frame.midX) < 1 }
        func waitForView(flat: Bool) {
            wait(for: [expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { isFlat() == flat } }, evaluatedWith: nil)], timeout: 5)
            sleep(1)
        }
        func choose(_ item: String) {
            button(app, "Mehr").tap()
            XCTAssertTrue(button(app, item).waitForExistence(timeout: 5), item)
            button(app, item).tap()
        }
        XCTAssertFalse(isFlat())
        sleep(1)
        shoot("152-am-brett-3d")
        tapSquare(app, "f1")
        sleep(1)
        shoot("153-am-brett-3d-figur-gewaehlt")
        tapSquare(app, "f1")
        choose("Brett drehen")
        sleep(1)
        XCTAssertGreaterThan(far.frame.midY, corner.frame.midY, "Schwarz sitzt jetzt vorn")
        shoot("154-am-brett-3d-gedreht")
        choose("Brett drehen")
        sleep(1)
        choose("Brett flach zeigen")
        waitForView(flat: true)
        shoot("155-am-brett-flach")

        // Beim nächsten Mal ist die Ansicht noch dieselbe.
        interruptGame(app)
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        button(app, "Weiterspielen").tap()
        XCTAssertTrue(corner.waitForExistence(timeout: 5))
        waitForView(flat: true)
        choose("Brett in 3D zeigen")
        waitForView(flat: false)
        play(app, "b1", "c3", "weißer Springer")
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("156-am-brett-3d-gezogen")

        // Ohne Brett zieht man auf dem Bildschirm, dafür liegt es flach.
        choose("Zum Bildschirm wechseln")
        waitForView(flat: true)
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Brett drehen").waitForExistence(timeout: 5))
        XCTAssertFalse(button(app, "Brett in 3D zeigen").exists)
        XCTAssertFalse(button(app, "Brett flach zeigen").exists)
    }

    /// Das Brett geht auf der Startseite aus und wieder an. Wird für ci.yml auch gefilmt.
    func testBoardComesAndGoes() throws {
        let app = launch("-wackelkontakt", "-partie", "e2e4,d7d5")
        let live = app.descendants(matching: .any)["Stellung auf deinem Brett"], last = app.descendants(matching: .any)["Letzte Stellung"]
        let main = button(app, "Weiterspielen")
        XCTAssertTrue(live.waitForExistence(timeout: 20))
        let place = main.frame
        // Beides wechselt alle vier Sekunden. Auf langsamen Rechnern dauert schon ein Blick so lange, dann gilt der nächste Wechsel.
        for _ in 0..<2 {
            XCTAssertTrue(last.waitForExistence(timeout: 30))
            sleep(1)
            XCTAssertEqual(main.frame.minY, place.minY, accuracy: 1, "Die Hauptaktion bleibt, wo sie ist")
            XCTAssertTrue(live.waitForExistence(timeout: 30))
        }
        sleep(1)
    }

    /// Mit Brett geht es erst weiter, wenn die Figuren wieder stehen. Das simulierte Brett holt die Züge nach.
    func testResumeRestoresTheBoard() throws {
        let app = launch("-partie", "e2e4,d7d5", "-boardMoves", "b1c3,c3b1,e2e4,d7d5")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        // Die Startseite zeigt, was wirklich auf dem Brett steht: noch die Grundstellung.
        XCTAssertTrue(app.descendants(matching: .any)["Stellung auf deinem Brett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("41-start-weiterspielen-verbunden")
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        XCTAssertTrue(button(app, "Zum Bildschirm wechseln").exists)
        // „Brett aufstellen“ steht schon oben, die Überschrift sagt gleich, was fehlt.
        let instruction = app.staticTexts["brettanweisung"]
        wait(for: [expectation(for: NSPredicate(format: "label MATCHES %@", "Noch \\d+ Felder stimmen nicht"), evaluatedWith: instruction)], timeout: 5)
        shoot("41-brett-aufstellen")
        waitForStatus(app, "Dein Zug")
        XCTAssertFalse(app.staticTexts["brettanweisung"].exists)
        shoot("42-brett-steht")
    }

    /// Beim Aufbauen sagt die App zu jeder angehobenen Figur, wohin sie gehört oder dass sie wegkommt.
    func testPieceInHandWhileSettingUp() throws {
        let app = launch("-partie", "e2e4,d7d5,e4d5", "-brettstellung", "rnbqkb1r/ppp1pppp/3p4/3P4/6n1/8/PPPP1PPP/RNBQKBNR", "-angehoben", "d6,g4")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Brett aufstellen", timeout: 5)
        let instruction = app.staticTexts["brettanweisung"]
        func waitForInstruction(_ text: String) {
            wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: instruction)], timeout: 30)
        }
        waitForInstruction("Der schwarze Bauer kommt weg")
        shoot("150-aufstellen-figur-kommt-weg")
        waitForInstruction("Auf g8 gehört der schwarze Springer")
        sleep(1)
        shoot("151-aufstellen-figur-in-der-hand")
    }

    /// Zwei ohne App gespielte Partien importieren, auswerten und das Ergebnis nachtragen.
    func testLoadGamesFromBoard() throws {
        let app = launch("-speicher")
        let offer = app.buttons["2 Partien vom Brett importieren"]
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        let all = app.buttons["Alle"]
        reveal(all, in: app)
        // Mit eigenen Partien führt nur die Partienliste zum Import.
        XCTAssertFalse(offer.exists)
        shoot("80-start-partien-auf-dem-brett")
        all.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        sleep(1)
        shoot("80-partien-auf-dem-brett")
        offer.tap()
        // Zuerst nur die neueste, auf dem Brett bleibt alles liegen.
        let newest = app.buttons["Neueste Partie importieren"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        sleep(1)
        shoot("81-partien-vom-brett")
        newest.tap()
        XCTAssertTrue(app.staticTexts["Eine Partie importiert"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("81-neueste-geladen")
        app.switches["Ältere Partien importieren"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let older = app.buttons["Ältere Partien importieren"]
        XCTAssertTrue(older.waitForExistence(timeout: 5))
        sleep(1)
        shoot("81-aeltere-laden")
        older.tap()
        XCTAssertTrue(app.staticTexts["2 Partien importiert"].waitForExistence(timeout: 20))
        sleep(1)
        shoot("82-partien-geladen")
        // Dieselbe Zeile steht verdeckt auch in der Partienliste.
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zu zweit, vom Brett importiert' AND label CONTAINS 'Ergebnis offen'"))
        try XCTUnwrap(rows.allElementsBoundByIndex.first { $0.isHittable }).tap()
        waitForReview(app)
        XCTAssertTrue(app.staticTexts["Ergebnis offen"].exists)
        let enter = app.buttons["Ergebnis eintragen"]
        XCTAssertTrue(enter.exists)
        sleep(1)
        shoot("83-ergebnis-offen")
        enter.tap()
        app.buttons["Weiß gewinnt"].tap()
        XCTAssertTrue(app.staticTexts["Weiß gewinnt"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Die Partie endete nach'")).firstMatch.exists)
        sleep(1)
        shoot("84-ergebnis-eingetragen")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Importieren"].waitForExistence(timeout: 5))
        XCTAssertFalse(offer.exists)
        sleep(1)
        shoot("86-partieliste")
        let load = app.buttons["Importieren"].frame
        XCTAssertGreaterThan(load.width, load.height * 2, "Neben dem Symbol fehlt das Wort")
        loadGames(app, from: "Vom Bluetooth-Schachbrett", shot: "86-importieren")
        XCTAssertTrue(app.staticTexts["Keine neue Partie auf dem Brett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("87-keine-neue-partie")
    }

    /// Ohne eigene Partien gibt es auf der Startseite keinen Weg zur Partienliste, dann steht der Import dort.
    func testStoredGamesBeforeTheFirstGame() throws {
        let app = launch("-speicher", "-einfuehrung")
        let skip = app.buttons["Intro überspringen"]
        XCTAssertTrue(skip.waitForExistence(timeout: 20))
        skip.tap()
        let offer = app.buttons["2 Partien vom Brett importieren"]
        XCTAssertTrue(offer.waitForExistence(timeout: 20))
        XCTAssertGreaterThan(offer.frame.minY, button(app, "Zu zweit").frame.maxY)
        sleep(1)
        shoot("88-start-ohne-partien")
        reveal(offer, in: app)
        offer.tap()
        XCTAssertTrue(app.buttons["Neueste Partie importieren"].waitForExistence(timeout: 5))
    }

    /// Ohne verbundenes Brett, hell und mit sehr großer Schrift.
    func testLoadGamesWithoutBoard() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        let all = app.buttons["Alle"]
        for _ in 0..<4 where !all.exists || all.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        all.tap()
        XCTAssertTrue(app.buttons["Importieren"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("88-hell-partieliste-gross")
        loadGames(app, from: "Vom Bluetooth-Schachbrett")
        XCTAssertTrue(app.staticTexts["Verbinde zuerst dein Bluetooth-Schachbrett"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("88-hell-ohne-brett")
        connectBoard(app)
        XCTAssertTrue(app.staticTexts["Keine Partie auf dem Brett"].waitForExistence(timeout: 5))
    }

    /// Erst in „Neue Partie“ ans Brett gedacht: Von dort verbinden und gleich darauf spielen.
    func testConnectFromNewGame() throws {
        let app = launch("-getrennt", "-boardMoves", "e2e4")
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.navigationBars["Gegen Computer"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertLessThanOrEqual(app.switches["Live-Coach"].frame.maxY, button(app, "Partie starten").frame.minY, "Alles soll ohne Rollen zu sehen sein")
        shoot("115-neue-partie-ohne-brett")
        connectBoard(app, shot: "116-neue-partie-brett-suche")
        let row = app.descendants(matching: .any)["Bluetooth-Schachbrett, Chessnut Simulator verbunden"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertLessThan(row.frame.height, 55, "Der Status des Bretts soll in eine Zeile passen")
        shoot("117-neue-partie-mit-brett")
        button(app, "Partie starten").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
    }

    /// Wo der Status des Bretts steht, lässt es sich auch trennen, und es kommt nicht von selbst wieder.
    func testDisconnectWhereTheBoardIsShown() throws {
        let app = launch("-boardMoves", "e2e4"), disconnect = button(app, "Brett trennen")
        XCTAssertTrue(connectedBoard(app).waitForExistence(timeout: 20))
        connectedBoard(app).tap()
        XCTAssertTrue(disconnect.waitForExistence(timeout: 5))
        sleep(1)
        checkNote(disconnect, "Kann jederzeit wieder verbunden werden")
        shoot("121-start-brett-trennen")
        disconnect.tap()
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 5))
        XCTAssertFalse(connectedBoard(app).waitForExistence(timeout: 5), "Ein getrenntes Brett bleibt getrennt")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(app.navigationBars["Gegen Computer"].waitForExistence(timeout: 5))
        connectBoard(app)
        let row = app.buttons["Bluetooth-Schachbrett, Chessnut Simulator verbunden"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(disconnect.waitForExistence(timeout: 5))
        sleep(1)
        checkNote(disconnect, "und in der App spielen")
        shoot("122-neue-partie-brett-trennen")
        disconnect.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].exists)
    }

    /// Nach einem Abbruch wartet die Startseite auf das Brett, bis man es lässt.
    func testStopWaitingForALostBoard() throws {
        let app = launch("-brett-weg"), lost = button(app, "Chessnut Simulator, Wird wieder verbunden"), stop = button(app, "Verbinden abbrechen")
        XCTAssertTrue(lost.waitForExistence(timeout: 20))
        lost.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        sleep(1)
        shoot("121-start-brett-weg-menue")
        stop.tap()
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 5))
        XCTAssertFalse(lost.exists)
    }

    /// Unter iOS 26 zeigt das Menü den Zusatz, gibt ihn aber nirgends als Text heraus. Dort hilft nur das Bild.
    private func checkNote(_ item: XCUIElement, _ note: String) {
        if #available(iOS 27, *) { XCTAssertTrue(item.label.contains(note), item.label) }
    }

    /// Bluetooth abgelehnt: Das Fenster erklärt, wozu es gut ist, und lässt einen auch ohne Brett weiter.
    func testBluetoothDenied() throws {
        let app = launch("-ohne-bluetooth")
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 20))
        shoot("122-start-ohne-bluetooth")
        tapConnectBoard(app)
        let reason = app.staticTexts["Dein Brett braucht Bluetooth"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Einstellungen öffnen"].isHittable)
        sleep(1)
        shoot("123-bluetooth-abgelehnt")
        let optional = app.staticTexts["Das Brett ist optional. Spielen kannst du jederzeit auch ohne."]
        XCTAssertLessThanOrEqual(optional.frame.maxY, app.buttons["Einstellungen öffnen"].frame.minY, "Alles soll ohne Rollen zu sehen sein")
        app.buttons["Ohne Brett weiter"].tap()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        XCTAssertTrue(button(app, "Neue Partie").isHittable)
    }

    /// Mit großer Schrift muss man rollen, die beiden Wege bleiben aber unten stehen.
    func testBluetoothDeniedLargeText() throws {
        let app = launch("-ohne-bluetooth", "-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.buttons["Bluetooth-Schachbrett verbinden"].waitForExistence(timeout: 20))
        tapConnectBoard(app)
        XCTAssertTrue(app.staticTexts["Dein Brett braucht Bluetooth"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("124-hell-bluetooth-abgelehnt-grosse-schrift")
        XCTAssertTrue(app.buttons["Einstellungen öffnen"].isHittable)
        XCTAssertTrue(app.buttons["Ohne Brett weiter"].isHittable)
    }

    /// Ohne Brett in der Nähe hört die Suche auf und lässt sich wiederholen.
    func testBoardNotFound() throws {
        let app = launch("-hell", "-ohne-brett")
        openTwoPlayer(app)
        XCTAssertTrue(app.navigationBars["An diesem Gerät"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("118-hell-zu-zweit-ohne-brett")
        tapConnectBoard(app)
        let search = app.staticTexts["Brett wird gesucht"], failure = app.staticTexts["Kein Brett gefunden"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        sleep(1)
        shoot("119-hell-brett-suche")
        XCTAssertTrue(failure.waitForExistence(timeout: 25))
        sleep(1)
        shoot("120-hell-kein-brett-gefunden")
        app.buttons["Noch einmal suchen"].tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(failure.waitForExistence(timeout: 25))
        app.navigationBars["Bluetooth-Schachbrett"].buttons["Schließen"].tap()
        XCTAssertTrue(failure.waitForNonExistence(timeout: 5))
        XCTAssertTrue(button(app, "Partie starten").isHittable)
    }
}
