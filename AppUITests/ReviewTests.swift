import XCTest

/// Auswertung, Aufgaben und Liste der Partien.
@MainActor
final class ReviewTests: UITestCase {
    /// Stockfish wertet eine ganze Partie aus, dann führt der Coach durch die Highlights.
    func testGuidedReview() throws {
        let app = launch()
        openReview(app)
        // Erst welche Partie das ist, dann spricht der Coach.
        XCTAssertTrue(app.navigationBars["Partiedetails"].exists)
        let title = app.staticTexts["Verloren gegen den Computer"], text = app.staticTexts["Matt nach 17 Zügen"]
        let board = app.descendants(matching: .any)["Schlussstellung"], coach = app.buttons["Mit Jess besprechen"]
        XCTAssertTrue(title.exists)
        XCTAssertLessThan(title.frame.maxY, text.frame.minY)
        XCTAssertLessThan(board.frame.maxX, title.frame.minX)
        XCTAssertLessThan(max(board.frame.maxY, text.frame.maxY), app.otherElements["Jess"].firstMatch.frame.minY)
        XCTAssertLessThan(coach.frame.maxY, app.frame.maxY - 40, "Die Hauptaktion soll ohne Rollen zu sehen sein")
        shoot("08-auswertung-uebersicht")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Details"].exists)
        // Das Brett rollt mit der Seite weg.
        XCTAssertFalse(board.isHittable)
        shoot("08b-auswertung-details")
        app.buttons["Mit Jess besprechen"].tap()
        // Es geht sofort mit dem ersten Highlight los.
        let next = app.buttons["Nächstes Highlight"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Nur Highlights"].exists)
        XCTAssertFalse(app.buttons["Vorheriges Highlight"].isEnabled)
        // Wer zu schnell tippt, überspringt nichts.
        next.doubleTap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 von '")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 von '")).firstMatch.exists)
        app.buttons["Vorheriges Highlight"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 von '")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        let better = app.buttons["Was wäre besser gewesen?"]
        goToRefinement(app)
        // Rechts daneben steht beim letzten Highlight „Zum Abschluss“.
        let bar = app.buttons["Vorheriges Highlight"], closing = app.buttons["Zum Abschluss"]
        sleep(1)
        shoot("10-coach-highlight")
        // Alle Fragen stehen in einer Reihe, die sich seitlich rollen lässt. Weiterspielen ist keine Frage und steht darunter.
        let plan = secondQuestion(app), point = app.buttons["Worauf kommt es jetzt an?"], onward = app.buttons["Ab hier weiterspielen"]
        XCTAssertEqual(better.frame.midY, plan.frame.midY, accuracy: 1)
        XCTAssertEqual(better.frame.midY, point.frame.midY, accuracy: 1)
        XCTAssertGreaterThan(onward.frame.minY, better.frame.maxY)
        XCTAssertEqual(better.frame.maxX, onward.frame.maxX, accuracy: 1, "Die Reihe beginnt rechts")
        XCTAssertGreaterThanOrEqual(better.frame.minX, 0)
        XCTAssertGreaterThan(plan.frame.maxX, 24, "Angeschnitten verrät die nächste Frage, dass es mehr gibt")
        if onward.frame.maxY < bar.frame.minY {
            for _ in 0..<3 where point.frame.minX < 0 { better.swipeRight(); sleep(1) }
            XCTAssertGreaterThanOrEqual(point.frame.minX, 0)
            shoot("10-coach-fragen-gerollt")
            for _ in 0..<4 where better.frame.maxX > app.frame.maxX { point.swipeLeft(); sleep(1) }
        }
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
        XCTAssertLessThan(toggle.frame.maxY, bar.frame.minY - 16)
        toggle.tap()
        XCTAssertTrue(app.buttons["Besseren Zug zeigen"].waitForExistence(timeout: 5))
        // Die übrigen Fragen stehen darunter. Schreiben kann man dem Coach nicht.
        XCTAssertEqual(app.textFields.count + app.textViews.count, 0)
        XCTAssertTrue(point.exists)
        XCTAssertFalse(better.exists)
        XCTAssertLessThan(app.staticTexts["Du: Was wäre besser gewesen?"].frame.maxY, plan.frame.minY)
        for _ in 0..<4 where point.frame.maxY > bar.frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("10d-coach-fragen")
        for _ in 0..<3 where point.frame.minX < 0 { plan.swipeRight() }
        point.tap()
        let reply = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bring zuerst deinen König'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        sleep(2)
        shoot("10e-coach-antwort")
        XCTAssertLessThan(reply.frame.maxY, bar.frame.minY - 16)
        XCTAssertFalse(point.exists, "Die Frage ist jetzt die Nachricht des Nutzers")
        // Die letzte Frage passt ohne Rollen und steht rechts, bündig mit dem Knopf darunter.
        XCTAssertEqual(plan.frame.maxX, onward.frame.maxX, accuracy: 1)
        // Das gilt auch, wenn die Karte beim Fragen schon oben ist.
        func ask(isRaised: Bool) {
            XCTAssertEqual(card.label, isRaised ? "Ganzes Brett zeigen" : "Mehr Platz zum Lesen")
            // Unter einer schon beantworteten Frage liegt die Reihe halb hinter der Leiste, der Tipp träfe „Nächstes Highlight“.
            for _ in 0..<4 where better.frame.maxY > bar.frame.minY - 16 { app.swipeUp(velocity: .slow) }
            better.tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            sleep(1)
            XCTAssertLessThan(toggle.frame.maxY, bar.frame.minY - 16)
        }
        // Einmal hin und zurück, dann ist die Frage wieder offen. Vielleicht folgen nur noch Fehler zum Selbstlösen,
        // das kann von Auswertung zu Auswertung wechseln.
        (next.exists ? next : closing).tap()
        sleep(1)
        app.buttons["Vorheriges Highlight"].tap()
        XCTAssertTrue(better.waitForExistence(timeout: 5))
        sleep(1)
        if card.label == "Mehr Platz zum Lesen" {
            card.tap()
            sleep(1)
        }
        ask(isRaised: true)
        var isRaised = true
        for _ in 0..<6 where next.exists {
            next.tap()
            // Wer selbst ziehen soll, bekommt das ganze Brett.
            if app.buttons["Zeig die Lösung"].waitForExistence(timeout: 1) { isRaised = false }
            guard better.waitForExistence(timeout: 2) else { continue }
            ask(isRaised: isRaised)
            isRaised = true
        }
        closing.tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("10c-coach-ende")
        let position = app.descendants(matching: .any)["entscheidende-stellung"], again = app.buttons["Neue Partie"]
        XCTAssertLessThan(app.otherElements["Jess"].firstMatch.frame.maxY, position.frame.minY, "Erst der Vorsatz, dann das Bild dazu")
        XCTAssertLessThan(again.frame.maxY, app.buttons["Fertig"].frame.minY, "Alles ohne Rollen zu sehen")
        app.buttons["Fertig"].tap()
        // Beide Wege öffnen sich zuverlässig und beginnen jedes Mal wieder vorn.
        for (way, first) in [("Vollständige Analyse", "Erster Zug"), ("Mit Jess besprechen", "Nächstes Highlight"),
                             ("Vollständige Analyse", "Erster Zug"), ("Mit Jess besprechen", "Nächstes Highlight")] {
            let link = app.buttons[way]
            XCTAssertTrue(link.waitForExistence(timeout: 5))
            if way == "Vollständige Analyse" { reveal(link, in: app, velocity: .slow) } else { for _ in 0..<4 where !link.isHittable { app.swipeDown() } }
            link.tap()
            XCTAssertTrue(app.buttons[first].waitForExistence(timeout: 5), way)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Fehlversuch, neuer Versuch, Lösung, Nachfrage, dann ab hier gegen den Computer weiterspielen und zurück an dieselbe Stelle.
    func testSolveMistakes() throws {
        let app = launch("-falle")
        openReview(app)
        let coach = app.buttons["Mit Jess besprechen"], agenda = coach.value as? String ?? ""
        XCTAssertTrue(agenda.hasPrefix("Besprochen werden ein Fehler") && agenda.contains("eine verpasste Chance"), agenda)
        XCTAssertLessThan(coach.frame.maxY, app.frame.maxY - 40, "Die Hauptaktion soll ohne Rollen zu sehen sein")
        shoot("110-fehler-uebersicht")
        app.buttons["Mit Jess besprechen"].tap()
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
        let asked = app.staticTexts["Du: Was ging bei meinem Zug schief?"], title = app.staticTexts["Springer nicht gewonnen"]
        XCTAssertGreaterThan(title.frame.minY - asked.frame.maxY, 24)

        // Beim nächsten Fehler liegt die Karte wieder unten.
        goToExercise(app)
        let place = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9] von [0-9]'")).firstMatch.label
        sleep(2)
        XCTAssertEqual(app.buttons["karte"].label, "Mehr Platz zum Lesen")
        shoot("115b-fehler-naechster")
        solution.tap()
        XCTAssertTrue(app.buttons["Gespielten Zug zeigen"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("116-fehler-aufgeloest")

        let onward = app.buttons["Ab hier weiterspielen"]
        for _ in 0..<4 where !onward.exists || onward.frame.maxY > app.buttons["Vorheriges Highlight"].frame.minY - 16 { app.swipeUp(velocity: .slow) }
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
        XCTAssertTrue(app.navigationBars["Mit Jess"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[place].exists)
        sleep(1)
        shoot("121-weiterspielen-zurueck")
        // Zurückgeblättert bleibt der gelöste Fehler gelöst.
        app.buttons["Vorheriges Highlight"].tap()
        if !flaw.waitForExistence(timeout: 3) { app.buttons["Vorheriges Highlight"].tap() }
        XCTAssertTrue(flaw.waitForExistence(timeout: 5))
        XCTAssertFalse(solution.exists)
    }

    /// Mit verbundenem Brett lässt sich die Stellung dort aufbauen. Hell und mit sehr großer Schrift.
    func testSolveMistakeOnBoardWithLargeText() throws {
        let app = launch("-falle", "-hell", "-boardMoves", "e2e4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        app.buttons["Mit Jess besprechen"].tap()
        goToExercise(app)
        sleep(2)
        shoot("122-hell-fehler-suchen")
        let board = app.buttons["Ich probiere es am Brett"]
        for _ in 0..<4 where !board.exists || board.frame.maxY > app.buttons["Vorheriges Highlight"].frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("123-hell-fehler-antworten")
        board.tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("124-hell-fehler-am-brett")
        XCTAssertFalse(board.exists)
    }

    /// Vollständige Analyse: Zug für Zug, andere Züge zur Wahl, eigene Versuche, Zugtabelle und Sprung von Highlight zu Highlight.
    func testFullAnalysis() throws {
        let app = launch()
        openReview(app)
        openFullAnalysis(app)
        let first = app.buttons["Erster Zug"], next = app.buttons["Nächster Zug"], back = app.buttons["Vorheriger Zug"], home = app.buttons["Zur Partie"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        sleep(1)
        shoot("17-analyse-anfang")
        XCTAssertFalse(back.isEnabled)
        first.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bauer nach e4'")).firstMatch.waitForExistence(timeout: 5))
        // Hier spricht niemand.
        XCTAssertFalse(app.buttons["Coach dazuholen"].exists)
        // 1. … e5 2. Sf3 d6: Der Nutzer spielt Schwarz und steht am eigenen Zug.
        for _ in 0..<3 { next.tap() }
        let played = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bauer nach d6, gespielt, Bewertung' AND label CONTAINS 'der Spieler'")).firstMatch
        XCTAssertTrue(played.waitForExistence(timeout: 30))
        XCTAssertTrue(played.isSelected)
        // Brett, Verlauf und die ersten Züge zur Wahl passen ohne Rollen auf den kleinsten Bildschirm.
        shoot("18-analyse")

        // Auch wer auf dem Brett ansetzt, rollt die Seite. Dabei wird es kleiner und bleibt stehen.
        let field = app.descendants(matching: .any)["feld-e4"], enlarge = app.buttons["Großes Brett zeigen"]
        let size = field.frame.width, line = app.staticTexts["So könnte es weitergehen"]
        let start = line.frame.minY
        XCTAssertFalse(enlarge.exists)
        scroll(app, by: -240, from: app.descendants(matching: .any)["feld-e6"])
        XCTAssertTrue(enlarge.waitForExistence(timeout: 5))
        sleep(1)
        shoot("18b-analyse-zuege-zur-wahl")
        XCTAssertLessThan(line.frame.minY, start - 160)
        XCTAssertEqual(field.frame.width, size / 2, accuracy: 3)
        XCTAssertGreaterThan(field.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        // Weiterblättern lässt die Seite, wo sie ist.
        back.tap()
        next.tap()
        XCTAssertTrue(played.waitForExistence(timeout: 5))
        XCTAssertTrue(enlarge.exists)
        enlarge.tap()
        XCTAssertTrue(enlarge.waitForNonExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(field.frame.width, size, accuracy: 1)
        scroll(app, by: -100)

        // Ein anderer Zug: Das Brett zeigt ihn, die Partie bleibt, wo sie war.
        let other = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bewertung' AND label CONTAINS 'der Spieler' AND NOT label CONTAINS 'gespielt'")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        other.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ausprobiert"].exists)
        sleep(2)
        shoot("19-analyse-anderer-zug")
        home.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        waitForPiece(app, "d6", "schwarzer Bauer")
        // Gezogen werden darf erst, wenn der Zug auf dem Brett zu Ende gespielt ist.
        sleep(1)

        // Eigene Züge auf dem Brett, zwei vor und zwei zurück. Eine eigene Figur zieht der Finger, statt zu rollen.
        let knight = app.descendants(matching: .any)["feld-b1"]
        knight.press(forDuration: 0.05, thenDragTo: app.descendants(matching: .any)["feld-c3"])
        waitForPiece(app, "c3", "weißer Springer")
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        sleep(1)
        play(app, "b8", "c6", "schwarzer Springer")
        sleep(3)
        shoot("19b-analyse-eigene-zuege")
        back.tap()
        waitForPiece(app, "b8", "schwarzer Springer")
        XCTAssertTrue(home.exists)
        back.tap()
        waitForPiece(app, "b1", "weißer Springer")
        XCTAssertTrue(next.waitForExistence(timeout: 5))

        // Die Tabelle rollt unter dem kleinen Brett durch, die Leiste bleibt frei.
        // Derselbe Zug steht nach dem Antippen auch unter den Zügen zur Wahl, dort mit „gespielt“.
        let castling = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lange Rochade, ' AND NOT label CONTAINS 'gespielt'")).firstMatch
        XCTAssertTrue(castling.waitForExistence(timeout: 5))
        for _ in 0..<20 where castling.frame.maxY > next.frame.minY - 40 { scroll(app, by: -120) }
        // Vor dem Tippen gemessen: Kommen gerade Zeilen dazu, liest der Test sonst einen Zwischenstand, den der Bildschirm nie zeigt.
        let place = castling.frame.minY
        castling.tap()
        XCTAssertTrue(castling.isSelected)
        sleep(3)
        shoot("20-analyse-tabelle")
        // Auch wenn darüber neue Zeilen dazukommen, bleibt die Tabelle stehen.
        XCTAssertEqual(castling.frame.minY, place, accuracy: 2)
        waitForPiece(app, "c1", "weißer König")
        // Beim Weiterblättern rollt sie mit.
        let reply = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Turm nach d8, ' AND NOT label CONTAINS 'gespielt'")).firstMatch
        for _ in 0..<5 { next.tap() }
        for _ in 0..<4 { back.tap() }
        sleep(3)
        shoot("20a-analyse-tabelle-weiter")
        XCTAssertTrue(reply.isSelected)
        XCTAssertGreaterThan(reply.frame.minY, enlarge.frame.maxY)
        XCTAssertLessThan(reply.frame.maxY, next.frame.minY)
        let highlights = app.switches["Nur Highlights"]
        // Antippbar meldet sich der Schalter schon, wenn er noch halb unter dem kleinen Brett steckt.
        for _ in 0..<20 where highlights.frame.minY < app.frame.height * 0.45 { scroll(app, by: 80) }
        highlights.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 5))
        XCTAssertFalse(castling.exists)
        scroll(app, by: -100)
        sleep(1)
        shoot("20b-analyse-nur-highlights")
        // Am Ende geht es von vorn los.
        let jump = app.buttons["Nächstes Highlight"], end = app.buttons["Zur Schlussstellung"], restart = app.buttons["Von vorn"]
        for _ in 0..<8 where jump.exists { jump.tap() }
        if end.exists { end.tap() }
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        sleep(2)
        shoot("20c-analyse-ende")
        restart.tap()
        XCTAssertTrue(app.buttons["Erstes Highlight"].waitForExistence(timeout: 5))
        XCTAssertTrue(enlarge.waitForNonExistence(timeout: 5))
        sleep(1)

        // Auch senkrecht auf dem Verlauf und auf einer fremden Figur rollt die Seite.
        let graph = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Deine Gewinnchance' AND value CONTAINS 'Prozent'")).firstMatch
        for start in [graph, app.descendants(matching: .any)["feld-e7"]] {
            scroll(app, by: -200, from: start)
            XCTAssertTrue(enlarge.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Erstes Highlight"].exists)
            enlarge.tap()
            XCTAssertTrue(enlarge.waitForNonExistence(timeout: 5))
            sleep(1)
        }
        // Waagerecht wählt der Finger dort einen Zug, und die Seite bleibt stehen.
        let top = graph.frame.minY
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: graph.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["Erstes Highlight"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(graph.frame.minY, top, accuracy: 1)
        sleep(1)
        shoot("20d-analyse-verlauf-gestrichen")
    }

    /// Rollt die Analyse um eine feste Strecke, ohne Schwung.
    private func scroll(_ app: XCUIApplication, by distance: CGFloat, from start: XCUIElement? = nil) {
        let from = start?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) ?? app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: distance < 0 ? 0.82 : 0.64))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Auch mit sehr großer Schrift bleibt die Analyse bedienbar.
    func testFullAnalysisWithLargeText() throws {
        let app = launch("-falle", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        openFullAnalysis(app)
        let next = app.buttons["Nächster Zug"]
        XCTAssertTrue(app.buttons["Erster Zug"].waitForExistence(timeout: 5))
        app.buttons["Erster Zug"].tap()
        for _ in 0..<12 { next.tap() }
        sleep(3)
        shoot("23-gross-analyse")
        for name in ["23b-gross-analyse-wahl", "23c-gross-analyse-tabelle"] {
            app.swipeUp()
            sleep(1)
            shoot(name)
        }
        // Auch ein langer Zug hat neben dem kleinen Brett Platz.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bauer schlägt den Springer auf c3, ' AND NOT label CONTAINS 'gespielt'")).firstMatch.tap()
        sleep(2)
        shoot("23d-gross-analyse-langer-zug")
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
        explainOpening(app, shot: "41c-hell-eroeffnung")
        app.buttons["Mit Jess besprechen"].tap()
        XCTAssertTrue(app.buttons["Nächstes Highlight"].waitForExistence(timeout: 5))
        burst("42-uebergang")
        sleep(2)
        shoot("43-hell-coach-highlight")
        goToRefinement(app)
        app.buttons["Was wäre besser gewesen?"].tap()
        burst("43-uebergang")
        sleep(2)
        shoot("44-hell-coach-besser")
        XCTAssertLessThan(app.buttons["Gespielten Zug zeigen"].frame.maxY, app.buttons["Vorheriges Highlight"].frame.minY - 16)
        app.navigationBars.buttons.firstMatch.tap()
        openFullAnalysis(app)
        XCTAssertTrue(app.buttons["Erster Zug"].waitForExistence(timeout: 5))
        app.buttons["Erster Zug"].tap()
        for _ in 0..<6 { app.buttons["Nächster Zug"].tap() }
        sleep(3)
        shoot("45-hell-analyse")
        app.swipeUp()
        sleep(1)
        shoot("45b-hell-analyse-tabelle")
    }

    /// Das Fenster spielt die Züge der Eröffnung vor und steht dann still.
    private func explainOpening(_ app: XCUIApplication, shot: String) {
        let row = button(app, "Eröffnung")
        for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
        shoot("\(shot)-zeile")
        row.tap()
        XCTAssertTrue(app.staticTexts["Philidor-Verteidigung"].waitForExistence(timeout: 5))
        shoot("\(shot)-anfang")
        XCTAssertTrue(app.staticTexts["1. e4 e5 2. Sf3 d6"].exists)
        sleep(4)
        shoot(shot)
        app.buttons["Schließen"].tap()
        XCTAssertTrue(app.staticTexts["Philidor-Verteidigung"].waitForNonExistence(timeout: 5))
    }

    /// Hell und mit sehr großer Schrift bleibt die Auswertung lesbar und bedienbar.
    func testReviewLightWithLargeText() throws {
        let app = launch("-hell", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        shoot("21-hell-uebersicht")
        app.swipeUp()
        shoot("21b-hell-vergleich")
        explainOpening(app, shot: "21c-hell-eroeffnung")
        app.buttons["Mit Jess besprechen"].tap()
        XCTAssertTrue(app.buttons["Nächstes Highlight"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("22-hell-highlight")
        app.swipeUp()
        sleep(1)
        shoot("22b-hell-highlight-text")
    }

    /// Ist das Tageslimit erreicht, geht es mit den kurzen Texten weiter, und der Coach sagt, warum.
    func testDailyLimit() throws {
        let note = NSPredicate(format: "label CONTAINS 'Tageslimit ist erreicht'")
        // Die KI fragt der Coach nur, wenn er selbst nichts Klares findet. Das hängt davon ab, was die Engine gerade sieht,
        // deshalb mehrere Züge, die nur allgemein schwach sind.
        var app = XCUIApplication()
        for (moves, from, to) in [("e2e4,e7e5", "g2", "g4"), ("e2e4,e7e5,f1c4,f8c5", "g2", "g3"), ("e2e4,d7d5", "b1", "a3"), ("e2e4,e7e5", "g2", "g4")] {
            app = launch("-tageslimit", "-partie", moves)
            XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
            button(app, "Weiterspielen").tap()
            waitForStatus(app, "Dein Zug")
            tapSquare(app, from)
            tapSquare(app, to)
            let nudge = app.buttons["coach-meldung"]
            guard nudge.waitForExistence(timeout: 30) else { continue }
            nudge.tap()
            if app.staticTexts.matching(note).firstMatch.waitForExistence(timeout: 10) { break }
        }
        XCTAssertTrue(app.staticTexts.matching(note).firstMatch.exists)
        XCTAssertTrue(button(app, "Was wäre besser?").isEnabled)
        sleep(1)
        shoot("95-tageslimit-partie")
        app.terminate()

        app = launch("-tageslimit")
        openReview(app)
        app.buttons["Mit Jess besprechen"].tap()
        // Beim Durchgehen lenkt der Ausfall nicht ab, am Ende erklärt er die kurzen Texte.
        let next = app.buttons["Nächstes Highlight"], end = app.buttons["Zum Abschluss"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<12 where !end.waitForExistence(timeout: 1) { next.tap() }
        end.tap()
        XCTAssertTrue(app.staticTexts.matching(note).firstMatch.waitForExistence(timeout: 10))
        // Heute bringt ein zweiter Versuch nichts.
        XCTAssertFalse(app.buttons["Noch einmal"].exists)
        shoot("96-tageslimit-auswertung")
        // Vom Abschluss gleich in die nächste Partie, wieder gegen den Computer.
        let again = app.buttons["Neue Partie"], bar = app.buttons["Fertig"]
        for _ in 0..<3 where again.frame.maxY > bar.frame.minY - 16 { app.swipeUp(velocity: .slow) }
        again.tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
    }

    /// Eine neue Partie verdrängt die unterbrochene nicht: Sie steht in der Liste, lässt sich fortsetzen und löschen.
    func testInterruptedGames() throws {
        let app = launch("-partie", "e2e4,d7d5")
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["Letzte Stellung"].exists)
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
        // Die ältere der beiden: Auf d5 steht der schwarze Bauer. Wie bei jeder Partie kommt erst ihre Seite.
        interrupted.element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["Partiedetails"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unterbrochene Partie gegen den Computer"].exists)
        XCTAssertTrue(app.staticTexts["Zug 2, du bist dran"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["Letzte Stellung"].exists)
        XCTAssertFalse(app.buttons["Mit Jess besprechen"].exists)
        sleep(1)
        shoot("39-partiedetails-unterbrochen")
        app.buttons["Weiterspielen"].tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d5", "schwarzer Bauer")
        waitForPiece(app, "e4", "weißer Bauer")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Weiterspielen"].waitForExistence(timeout: 5))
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
        // Die andere auf ihrer Seite. Danach steht wieder die Liste da.
        interrupted.firstMatch.tap()
        XCTAssertTrue(app.buttons["Weiterspielen"].waitForExistence(timeout: 5))
        button(app, "Mehr").tap()
        XCTAssertTrue(button(app, "Als PGN teilen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("40b-partiedetails-menue")
        button(app, "Partie löschen").tap()
        XCTAssertTrue(app.navigationBars["Partien"].waitForExistence(timeout: 5))
        XCTAssertTrue(interrupted.firstMatch.waitForNonExistence(timeout: 5))
        // Zurückgeholt lässt sie sich weiterspielen wie zuvor.
        app.buttons["Rückgängig"].tap()
        XCTAssertTrue(interrupted.firstMatch.waitForExistence(timeout: 5))
        interrupted.firstMatch.tap()
        app.buttons["Weiterspielen"].tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d4", "weißer Bauer")
    }

    /// Gelöscht wird ohne Rückfrage, dafür auf Widerruf. Was Löschen bedeutet, steht nur beim ersten Mal dabei.
    func testDeletingGames() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Alle").waitForExistence(timeout: 20))
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Elo'"))
        let first = rows.firstMatch
        reveal(first, in: app)
        let title = first.label
        first.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Löschen"].waitForExistence(timeout: 5))
        app.buttons["Löschen"].tap()
        let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Bei Lichess bleibt sie erhalten'")).firstMatch
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[title].exists)
        sleep(1)
        shoot("40c-geloescht-erklaert")
        app.buttons["Rückgängig"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Partie gelöscht"].waitForNonExistence(timeout: 5))

        reveal(button(app, "Alle"), in: app)
        button(app, "Alle").tap()
        XCTAssertTrue(app.navigationBars["Partien"].waitForExistence(timeout: 5))
        sleep(1)
        for left in (0..<3).reversed() {
            rows.firstMatch.swipeLeft()
            XCTAssertTrue(app.buttons["Löschen"].waitForExistence(timeout: 5))
            app.buttons["Löschen"].tap()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == \(left)"), object: rows)
            XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
            XCTAssertTrue(app.staticTexts["Partie gelöscht"].exists)
            XCTAssertFalse(explanation.exists)
            if left == 2 { shoot("40d-geloescht") }
        }
        XCTAssertTrue(app.buttons["Partien importieren"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Partie gelöscht"].waitForNonExistence(timeout: 40), "Die Frist ist vorbei")
        shoot("40e-keine-partien")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Partie starten").waitForExistence(timeout: 5))
    }

    /// Von der Seite aus zu Ende gespielt: Beim Zurückgehen steht dort die Auswertung statt „Weiterspielen“.
    func testFinishingAnInterruptedGame() throws {
        let app = launch("-partie", "e2e4,d7d5")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Unterbrochen'")).firstMatch
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts["Zug 2, du bist dran"].waitForExistence(timeout: 5))
        app.buttons["Weiterspielen"].tap()
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        XCTAssertTrue(button(app, "Partie auswerten").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Verloren gegen den Computer"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Weiterspielen"].exists)
        waitForReview(app, timeout: 60)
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
}
