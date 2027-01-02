import XCTest

/// Auswertung, Aufgaben und Liste der Partien.
@MainActor
final class ReviewTests: UITestCase {
    /// Die App wertet Partien aus, bevor man sie öffnet. Dann steht das Fazit sofort da.
    func testGameOpensWithVerdict() throws {
        let app = launch("-nachholen")
        // Die neueste Partie kommt zuerst dran. In ihr hing nichts an einem einzelnen Zug, deshalb sieht man ihr das in der Liste nicht an.
        // Steht bei der nächsten der entscheidende Moment, sind beide fertig.
        let next = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Elo 1100' AND label CONTAINS 'Mattangriff'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 180), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Elo 1500' AND label CONTAINS 'Verloren'")).firstMatch
        for _ in 0..<4 where row.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        row.tap()
        XCTAssertTrue(app.buttons["Mit dem Coach besprechen"].waitForExistence(timeout: 3))
        shoot("08c-sofort-offen")
    }

    /// Stockfish wertet eine ganze Partie aus, dann führt der Coach durch die Highlights.
    func testGuidedReview() throws {
        let app = launch()
        openReview(app)
        // Erst welche Partie das ist, dann spricht der Coach.
        XCTAssertTrue(gamePage(app).exists)
        let title = app.staticTexts["Verloren gegen den Computer"], text = app.staticTexts["Matt nach 17 Zügen"]
        let board = app.descendants(matching: .any)["Schlussstellung"], coach = app.buttons["Mit dem Coach besprechen"]
        XCTAssertTrue(title.exists)
        XCTAssertLessThan(title.frame.maxY, text.frame.minY)
        XCTAssertLessThan(board.frame.maxX, title.frame.minX)
        XCTAssertLessThan(max(board.frame.maxY, text.frame.maxY), app.otherElements["Coach"].firstMatch.frame.minY)
        XCTAssertLessThan(coach.frame.maxY, app.frame.maxY - 40, "Die Hauptaktion soll ohne Rollen zu sehen sein")
        shoot("08-auswertung-uebersicht")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Partiedetails"].exists)
        // Das Brett rollt mit der Seite weg.
        XCTAssertFalse(board.isHittable)
        shoot("08b-auswertung-details")
        app.buttons["Mit dem Coach besprechen"].tap()
        // Es geht sofort mit dem ersten Highlight los.
        let next = app.buttons["Nächstes Highlight"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Nur Highlights"].exists)
        XCTAssertFalse(app.buttons["Vorheriges Highlight"].exists, "Vor dem ersten Highlight gibt es kein vorheriges")
        // Wer zu schnell tippt, überspringt nichts.
        next.doubleTap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 von '")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '2 von '")).firstMatch.exists)
        app.buttons["Vorheriges Highlight"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 von '")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        let better = betterQuestion(app)
        goToRefinement(app)
        // Rechts daneben steht beim letzten Highlight „Zum Abschluss“.
        let bar = tourBar(app), closing = app.buttons["Zum Abschluss"]
        sleep(1)
        shoot("10-coach-highlight")
        // Alle Fragen stehen in einer Reihe, die sich seitlich rollen lässt. Weiterspielen ist keine Frage und steht darunter.
        let plan = secondQuestion(app), point = app.buttons["Worauf kommt es jetzt an?"], onward = app.buttons["Ab hier weiterspielen"]
        XCTAssertEqual(better.frame.midY, plan.frame.midY, accuracy: 1)
        // Mehr als drei stehen nie da. Nach einem schwachen Zug rückt diese erst nach, wenn eine andere beantwortet ist.
        if point.exists { XCTAssertEqual(better.frame.midY, point.frame.midY, accuracy: 1) }
        XCTAssertGreaterThan(onward.frame.minY, better.frame.maxY)
        XCTAssertEqual(better.frame.maxX, onward.frame.maxX, accuracy: 1, "Die Reihe beginnt rechts")
        XCTAssertLessThanOrEqual(onward.frame.maxY, bar.frame.minY, "Beim Öffnen liegt nichts unter der Leiste")
        XCTAssertGreaterThanOrEqual(better.frame.minX, 0)
        XCTAssertGreaterThan(plan.frame.maxX, 24, "Angeschnitten verrät die nächste Frage, dass es mehr gibt")
        if point.exists, onward.frame.maxY < bar.frame.minY {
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
        let toggle = app.buttons["Zurück zum gespielten Zug"]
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
        XCTAssertLessThan(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Du: Was wäre'")).firstMatch.frame.maxY, plan.frame.minY)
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
        XCTAssertLessThan(app.otherElements["Coach"].firstMatch.frame.maxY, position.frame.minY, "Erst der Vorsatz, dann das Bild dazu")
        XCTAssertLessThan(again.frame.maxY, app.buttons["Fertig"].frame.minY, "Alles ohne Rollen zu sehen")
        app.buttons["Fertig"].tap()
        // Beide Wege öffnen sich zuverlässig und beginnen jedes Mal wieder vorn.
        for (way, first) in [("Vollständige Analyse", "Nächster Zug"), ("Mit dem Coach besprechen", "Nächstes Highlight"),
                             ("Vollständige Analyse", "Nächster Zug"), ("Mit dem Coach besprechen", "Nächstes Highlight")] {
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
        let coach = app.buttons["Mit dem Coach besprechen"], agenda = coach.value as? String ?? ""
        XCTAssertTrue(agenda.hasPrefix("Besprochen werden ein Fehler") && agenda.contains("eine verpasste Chance"), agenda)
        XCTAssertLessThan(coach.frame.maxY, app.frame.maxY - 40, "Die Hauptaktion soll ohne Rollen zu sehen sein")
        shoot("110-fehler-uebersicht")
        app.buttons["Mit dem Coach besprechen"].tap()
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
        // Auf d2 stünde der König im Schach. Auch hier steht der Grund.
        tapSquare(app, "e1")
        tapSquare(app, "d2")
        let reason = app.staticTexts["Der Springer auf e4 bedroht das Feld."]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        sleep(1)
        shoot("161-zug-geht-nicht-aufgabe")
        reason.tap()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["Zurück zum gespielten Zug"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("116-fehler-aufgeloest")

        let onward = app.buttons["Ab hier weiterspielen"]
        for _ in 0..<4 where !onward.exists || onward.frame.maxY > tourBar(app).frame.minY - 16 { app.swipeUp(velocity: .slow) }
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
        resign(app)
        XCTAssertTrue(app.buttons["Noch einmal ab dieser Stellung"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("120-weiterspielen-ergebnis")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Mit dem Coach"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[place].exists)
        sleep(1)
        shoot("121-weiterspielen-zurueck")
        // Zurückgeblättert bleibt der gelöste Fehler gelöst.
        app.buttons["Vorheriges Highlight"].tap()
        if !flaw.waitForExistence(timeout: 3) { app.buttons["Vorheriges Highlight"].tap() }
        XCTAssertTrue(flaw.waitForExistence(timeout: 5))
        XCTAssertFalse(solution.exists)
    }

    /// Am Brett probieren und es sich anders überlegen. Alles dafür ist ohne Rollen zu sehen, auch auf dem kleinsten iPhone.
    func testChangeMindAboutTheBoard() throws {
        let app = launch("-falle", "-hell", "-boardMoves", "e2e4")
        openReview(app)
        app.buttons["Mit dem Coach besprechen"].tap()
        goToExercise(app)
        sleep(2)
        let there = app.buttons["Ich probiere es am Brett"], back = app.buttons["Doch lieber am Bildschirm"]
        let instruction = app.staticTexts["brettanweisung"], corner = app.descendants(matching: .any)["feld-a1"], bar = tourBar(app)
        let width = corner.frame.width
        shoot("124b-hell-am-brett-probieren")
        XCTAssertLessThanOrEqual(there.frame.maxY, bar.frame.minY)
        for _ in 0..<2 {
            there.tap()
            XCTAssertTrue(instruction.waitForExistence(timeout: 5))
            sleep(1)
            XCTAssertFalse(there.exists)
            XCTAssertLessThanOrEqual(back.frame.maxY, bar.frame.minY)
            XCTAssertLessThan(corner.frame.width, width, "Das echte Brett steht auf dem Tisch, hier zählt der Text")
            shoot("124c-hell-am-brett-aufstellen")
            back.tap()
            XCTAssertTrue(instruction.waitForNonExistence(timeout: 5))
            sleep(1)
            XCTAssertTrue(there.exists)
            XCTAssertEqual(corner.frame.width, width, accuracy: 1)
        }
        shoot("124d-hell-wieder-am-bildschirm")
        // Es geht dort weiter, wo man war.
        app.buttons["Gib mir einen Tipp"].tap()
        app.buttons["Zeig die Lösung"].tap()
        XCTAssertTrue(app.buttons["Zurück zum gespielten Zug"].waitForExistence(timeout: 5))
    }

    /// Mit verbundenem Brett lässt sich die Stellung dort aufbauen. Hell und mit sehr großer Schrift.
    func testSolveMistakeOnBoardWithLargeText() throws {
        let app = launch("-falle", "-hell", "-boardMoves", "e2e4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        app.buttons["Mit dem Coach besprechen"].tap()
        goToExercise(app)
        sleep(2)
        shoot("122-hell-fehler-suchen")
        let board = app.buttons["Ich probiere es am Brett"]
        for _ in 0..<4 where !board.exists || board.frame.maxY > tourBar(app).frame.minY - 16 { app.swipeUp(velocity: .slow) }
        shoot("123-hell-fehler-antworten")
        board.tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("124-hell-fehler-am-brett")
        XCTAssertFalse(board.exists)
        // Auch der Weg zurück ist erreichbar.
        let back = app.buttons["Doch lieber am Bildschirm"]
        XCTAssertLessThan(back.frame.minY, app.buttons["Gib mir einen Tipp"].frame.minY, "Bei großer Schrift steht der Rückweg zuerst")
        for _ in 0..<4 where back.frame.maxY > tourBar(app).frame.minY - 16 { app.swipeUp(velocity: .slow) }
        XCTAssertLessThanOrEqual(back.frame.maxY, tourBar(app).frame.minY)
        back.tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForNonExistence(timeout: 5))
    }

    /// Vollständige Analyse: Das Brett bleibt gleich groß, alles zu einem Zug passt ohne Rollen auf den Schirm. Blättern, andere Züge zur Wahl, eigene Versuche.
    func testFullAnalysis() throws {
        let app = launch()
        openReview(app)
        openFullAnalysis(app)
        let next = app.buttons["Nächster Zug"], back = app.buttons["Vorheriger Zug"], close = app.buttons["Schließen"]
        let ask = app.buttons["Coach fragen"], resume = app.buttons["Ab hier weiterspielen"], more = app.buttons["Mehr"], other = alternative(app)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        sleep(1)
        shoot("17-analyse-anfang")
        // Was es am Anfang nicht gibt, ist auch nicht zu sehen.
        XCTAssertFalse(back.exists)
        XCTAssertFalse(offersToContinue(app))
        XCTAssertTrue(ask.exists, "Hier steht nur der Verlauf, Antippen zeigt das ganze Fazit")
        // Text und Symbol auf einer Fläche läsen sich wie ein einziger Knopf.
        XCTAssertGreaterThan(app.buttons["Filter"].frame.minX, app.buttons["Züge"].frame.maxX + 8)
        let field = app.descendants(matching: .any)["feld-e4"], place = field.frame, low = more.frame, onward = next.frame
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        XCTAssertLessThan(other.frame.maxY, app.frame.maxY - 20, "Alles soll ohne Rollen zu sehen sein")

        // 1. e4 e5 2. Sf3 d6: Der Nutzer spielt Schwarz, die Pfeile führen von einem eigenen Zug zum nächsten.
        next.tap()
        XCTAssertTrue(shownMove(app, "Bauer nach e5").waitForExistence(timeout: 5))
        XCTAssertEqual(next.frame, onward, "Der Pfeil bleibt, wo er ist, wenn der andere dazukommt")
        next.tap()
        // Der gespielte Zug trägt dieselben Werte wie die anderen und steht nicht noch einmal unter ihnen.
        let played = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'gezeigter-zug' AND label MATCHES 'Bauer nach d6, .+, Bewertung.+ der Spieler'")).firstMatch
        XCTAssertTrue(played.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bauer nach d6'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Zug 2 von 17"].exists)
        sleep(2)
        shoot("18-analyse")
        app.swipeUp()
        sleep(1)
        XCTAssertEqual(field.frame, place, "Brett und Knöpfe bleiben, wo sie sind")
        XCTAssertEqual(more.frame, low)

        more.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        sleep(1)
        shoot("18b-analyse-mehr")
        app.buttons["Was die Zahlen bedeuten"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'gezählt in Bauern'")).firstMatch.waitForExistence(timeout: 5))
        let shares = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Die Prozente sagen'")).firstMatch
        XCTAssertLessThan(shares.frame.maxY, other.frame.minY, "Die Zahlen bleiben zu sehen, während man ihre Erklärung liest")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Stockfish' OR label CONTAINS 'Maia'")).firstMatch.exists)
        sleep(1)
        shoot("18c-analyse-zahlen")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        sleep(1)

        // Ein anderer Zug: Er geht zur Karte auf, die alles zur Partie verdeckt. Das Brett bleibt stehen und zeigt ihn.
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        other.tap()
        burst("19-aufgehen")
        XCTAssertTrue(app.navigationBars["Was wäre, wenn?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Gespielt: Bauer nach d6"].exists)
        XCTAssertEqual(field.frame, place, "Auch neben der Partie verrutscht nichts")
        XCTAssertFalse(ask.exists || played.exists || app.staticTexts["Zug 2 von 17"].exists, "Was zur Partie gehört, ist nicht zu sehen")
        XCTAssertFalse(app.buttons["Züge"].exists || app.buttons["Filter"].exists)
        XCTAssertEqual(app.navigationBars.buttons.count, 0, "Es gibt genau einen Weg zurück")
        XCTAssertLessThan(resume.frame.maxY, app.frame.maxY - 20)
        let verdict = app.staticTexts.matching(NSPredicate(format: "label IN {'Besser für dich', 'Etwa gleich gut', 'Schlechter für dich'}")).firstMatch
        XCTAssertTrue(verdict.waitForExistence(timeout: 30))
        sleep(2)
        shoot("19-analyse-anderer-zug")
        // Hier führen eigene Pfeile durch die Variante. Vor den ersten Zug geht es nicht, hinaus nur über das Schließen.
        let steps = app.buttons.matching(NSPredicate(format: "label MATCHES '.+, (Du|Gegner)(, Schach)?'"))
        XCTAssertTrue(steps.element(boundBy: 0).isSelected)
        XCTAssertFalse(back.exists)
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        next.tap()
        XCTAssertTrue(steps.element(boundBy: 1).wait(for: \.isSelected, toEqual: true, timeout: 5))
        sleep(1)
        shoot("19a-analyse-weiter")
        let first = steps.element(boundBy: 0), second = steps.element(boundBy: 1)
        XCTAssertLessThan(second.frame.minX, 24, "Der gezeigte Zug steht links")
        back.tap()
        XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 5))
        sleep(1)
        // Wischen blättert wie die Pfeile, und das Brett zieht mit.
        let start = second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -110, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 5))
        sleep(1)
        XCTAssertLessThan(second.frame.minX, 24, "Die Linie rastet beim Zug ein")
        back.tap()
        XCTAssertTrue(steps.element(boundBy: 0).wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(back.exists)
        close.tap()
        burst("19-zurueck")
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Zug 2 von 17"].exists, "Die Partie steht, wo sie war")
        waitForPiece(app, "d6", "schwarzer Bauer")
        // Gezogen werden darf erst, wenn der Zug auf dem Brett zu Ende gespielt ist.
        sleep(1)

        // Eigene Züge auf dem Brett. Auch sie öffnen die Karte, und in ihr geht es weiter.
        let knight = app.descendants(matching: .any)["feld-b1"]
        knight.press(forDuration: 0.05, thenDragTo: app.descendants(matching: .any)["feld-c3"])
        waitForPiece(app, "c3", "weißer Springer")
        XCTAssertTrue(app.navigationBars["Was wäre, wenn?"].waitForExistence(timeout: 5))
        sleep(1)
        play(app, "b8", "c6", "schwarzer Springer")
        sleep(3)
        shoot("19b-analyse-eigene-zuege")
        back.tap()
        waitForPiece(app, "b8", "schwarzer Springer")
        sleep(1)
        // Herunterziehen schließt wie das X.
        let title = app.staticTexts["Springer nach c3"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        waitForPiece(app, "b1", "weißer Springer")

        // Nach einem Schach sagt das Brett auch hier, warum eine Figur nicht darf.
        sleep(1)
        play(app, "f1", "b5", "weißer Läufer")
        sleep(1)
        tapSquare(app, "h7")
        let reason = app.staticTexts["Der Läufer auf b5 greift ihn an."]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        sleep(1)
        shoot("161-zug-geht-nicht-analyse")
        XCTAssertLessThan(reason.frame.maxY, resume.frame.minY, "Die Knöpfe bleiben frei")
        reason.tap()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        close.tap()
        waitForPiece(app, "f1", "weißer Läufer")
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))

        // Gedrückt gehalten läuft die Partie weiter. Waagerecht über den Verlauf gestrichen wählt der Finger einen Zug.
        next.press(forDuration: 3)
        XCTAssertFalse(app.staticTexts["Zug 2 von 17"].exists || app.staticTexts["Zug 3 von 17"].exists)
        let graph = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Deine Gewinnchance' AND value CONTAINS 'Prozent'")).element(boundBy: 1)
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: graph.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.staticTexts["Zug 17 von 17"].waitForExistence(timeout: 5))
        XCTAssertFalse(next.exists)
        XCTAssertFalse(offersToContinue(app))
        XCTAssertEqual(more.frame, low)
        sleep(2)
        shoot("20d-analyse-ende")
        // Das Matt des Gegners gehört als Schluss dazu, davor liegt der letzte eigene Zug.
        back.tap()
        XCTAssertTrue(app.staticTexts["Zug 16 von 17"].waitForExistence(timeout: 5))
        XCTAssertTrue(offersToContinue(app))
        next.tap()
        XCTAssertTrue(app.staticTexts["Zug 17 von 17"].waitForExistence(timeout: 5))
        XCTAssertFalse(next.exists)
    }

    /// Zugliste, Filter und Jess: Alles legt sich unter das Brett, das dabei stehen und bedienbar bleibt.
    func testAnalysisPanels() throws {
        let app = launch("-falle")
        openReview(app)
        openFullAnalysis(app)
        let next = app.buttons["Nächster Zug"], list = app.buttons["Züge"], filter = app.buttons["Filter"], close = app.buttons["Schließen"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<3 { next.tap() }
        let field = app.descendants(matching: .any)["feld-a1"], place = field.frame
        list.tap()
        XCTAssertTrue(app.staticTexts["Alle Züge"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("20-analyse-liste")
        XCTAssertEqual(field.frame, place)
        XCTAssertGreaterThan(close.frame.minY, place.maxY)
        // Antippen wirkt sofort auf das Brett darüber, die Liste bleibt offen.
        let row = app.buttons.matching(NSPredicate(format: "label MATCHES '.+, (Bester Zug|Guter Zug|Ungenau|Fehler|Patzer)'")).element(boundBy: 0)
        row.tap()
        XCTAssertTrue(row.isSelected)
        sleep(1)
        let legend = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Guter Zug: '")).firstMatch
        for _ in 0..<8 where !legend.exists || !legend.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))) }
        sleep(1)
        shoot("20a-analyse-einstufungen")

        // Der Filter gilt für die offene Liste, für Pfeile und Verlauf.
        filter.tap()
        let errors = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fehler, auch kleine'")).firstMatch
        XCTAssertTrue(errors.waitForExistence(timeout: 5))
        sleep(1)
        shoot("20b-analyse-filter")
        errors.tap()
        XCTAssertTrue(app.staticTexts["Fehler, auch kleine"].waitForExistence(timeout: 5))
        close.tap()
        let nextError = app.buttons["Nächster Fehler"]
        XCTAssertTrue(nextError.waitForExistence(timeout: 5))
        nextError.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '(Dein )?Fehler [0-9]+ von [0-9]+'")).firstMatch.waitForExistence(timeout: 5))
        sleep(3)
        shoot("20c-analyse-fehler")

        // Herunterziehen schließt wie das X.
        list.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        sleep(1)
        let title = app.staticTexts["Fehler, auch kleine"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))

        // Jess spricht über den gezeigten Zug, und das Brett zeigt, wovon die Rede ist.
        while nextError.exists, app.buttons.matching(NSPredicate(format: "label CONTAINS 'Beste Wahl'")).firstMatch.exists == false { nextError.tap() }
        app.buttons["Coach fragen"].tap()
        XCTAssertTrue(app.otherElements["Coach"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("21-analyse-jess")
        XCTAssertEqual(field.frame, place)
        let better = betterQuestion(app)
        if better.waitForExistence(timeout: 3) {
            better.tap()
            let played = app.buttons["Zurück zum gespielten Zug"]
            XCTAssertTrue(played.waitForExistence(timeout: 5))
            sleep(2)
            shoot("21b-analyse-jess-besser")
            // Die Antwort rückt ganz ins Bild, bis über den Home-Balken.
            XCTAssertLessThanOrEqual(played.frame.maxY, app.frame.maxY - 34)
        }
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(gamePage(app).waitForExistence(timeout: 5))
    }

    /// Beim Zug der Partie steht das Weiterspielen unter „Mehr“.
    private func offersToContinue(_ app: XCUIApplication) -> Bool {
        app.buttons["Mehr"].tap()
        XCTAssertTrue(app.buttons["Was die Zahlen bedeuten"].waitForExistence(timeout: 5))
        let isOffered = app.buttons["Ab hier weiterspielen"].exists
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(app.buttons["Was die Zahlen bedeuten"].waitForNonExistence(timeout: 5))
        return isOffered
    }

    /// Die Hauptaktion der Besprechung, also die Leiste unten. Sie steht auf jeder Seite.
    private func tourBar(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN {'Nächstes Highlight', 'Zum Abschluss', 'Fertig'}")).firstMatch
    }

    private func shownMove(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'gezeigter-zug' AND label CONTAINS %@", text)).firstMatch
    }

    /// Mit sehr großer Schrift rollt die Seite wie jede andere und bleibt bedienbar.
    func testFullAnalysisWithLargeText() throws {
        let app = launch("-falle", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        openReview(app)
        openFullAnalysis(app)
        let next = app.buttons["Nächster Zug"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<7 { next.tap() }
        sleep(3)
        shoot("23-gross-analyse")
        for name in ["23b-gross-analyse-wahl", "23c-gross-analyse-knoepfe"] {
            app.swipeUp()
            sleep(1)
            shoot(name)
        }
        XCTAssertTrue(app.buttons["Coach fragen"].isHittable)
        // Auch hier liegt die Karte unter dem Brett, und in ihr lässt sich bis zur Hauptaktion rollen.
        let other = alternative(app)
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        for _ in 0..<4 where !other.isHittable { app.swipeDown(velocity: .slow) }
        sleep(1)
        let left = other.frame.minY
        other.tap()
        let close = app.buttons["Schließen"], resume = app.buttons["Ab hier weiterspielen"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        sleep(2)
        shoot("23e-gross-analyse-anderer-zug")
        XCTAssertLessThan(app.descendants(matching: .any)["feld-a1"].frame.maxY, close.frame.minY)
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)), high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        for _ in 0..<12 where !resume.isHittable { low.press(forDuration: 0.05, thenDragTo: high) }
        sleep(1)
        shoot("23f-gross-analyse-weiterspielen")
        XCTAssertTrue(resume.isHittable)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(other.frame.minY, left, accuracy: 2, "Zurück an derselben Stelle der Seite")
        app.buttons["Züge"].tap()
        XCTAssertTrue(app.buttons["Schließen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("23d-gross-analyse-liste")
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
        app.buttons["Mit dem Coach besprechen"].tap()
        XCTAssertTrue(app.buttons["Nächstes Highlight"].waitForExistence(timeout: 5))
        burst("42-uebergang")
        sleep(2)
        shoot("43-hell-coach-highlight")
        goToRefinement(app)
        betterQuestion(app).tap()
        burst("43-uebergang")
        sleep(2)
        shoot("44-hell-coach-besser")
        XCTAssertLessThan(app.buttons["Zurück zum gespielten Zug"].frame.maxY, tourBar(app).frame.minY - 16)
        app.navigationBars.buttons.firstMatch.tap()
        openFullAnalysis(app)
        XCTAssertTrue(app.buttons["Nächster Zug"].waitForExistence(timeout: 5))
        for _ in 0..<4 { app.buttons["Nächster Zug"].tap() }
        sleep(3)
        shoot("45-hell-analyse")
        let other = alternative(app)
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        other.tap()
        burst("45d-uebergang")
        sleep(2)
        shoot("45e-hell-analyse-anderer-zug")
        // Auch heruntergezogen kehrt die Karte in ihre Kachel zurück.
        let close = app.buttons["Schließen"]
        let head = close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 120, dy: 0))
        head.press(forDuration: 0.05, thenDragTo: head.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        sleep(1)
        app.buttons["Züge"].tap()
        sleep(1)
        shoot("45b-hell-analyse-liste")
        app.buttons["Schließen"].tap()
        app.buttons["Coach fragen"].tap()
        sleep(1)
        shoot("45c-hell-analyse-jess")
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
        app.buttons["Mit dem Coach besprechen"].tap()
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
        // Danach ist es matt, der Coach meldet sich also sicher.
        var app = launch("-tageslimit", "-partie", "f2f3,e7e5")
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
        app.buttons["Mit dem Coach besprechen"].tap()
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
        interruptGame(app)
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 5))
        shoot("38-start-unterbrochen")
        button(app, "Alle").tap()
        let interrupted = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Unterbrochen'"))
        XCTAssertTrue(interrupted.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(interrupted.count, 2)
        shoot("39-partien-unterbrochen")
        // Die ältere der beiden: Auf d5 steht der schwarze Bauer. Wie bei jeder Partie kommt erst ihre Seite.
        interrupted.element(boundBy: 1).tap()
        XCTAssertTrue(gamePage(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unterbrochene Partie gegen den Computer"].exists)
        XCTAssertTrue(app.staticTexts["Zug 2, du bist dran"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["Letzte Stellung"].exists)
        XCTAssertFalse(app.buttons["Mit dem Coach besprechen"].exists)
        sleep(1)
        shoot("39-partiedetails-unterbrochen")
        app.buttons["Weiterspielen"].tap()
        waitForStatus(app, "Dein Zug")
        waitForPiece(app, "d5", "schwarzer Bauer")
        waitForPiece(app, "e4", "weißer Bauer")
        interruptGame(app)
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
        resign(app)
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
