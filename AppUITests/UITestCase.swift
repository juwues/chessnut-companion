import XCTest

/// Start der App und Handgriffe, die mehrere Bereiche brauchen. Läuft gegen echte Engines, aber simuliertes Brett (siehe App/Demo/Demo.swift).
@MainActor
class UITestCase: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    func launch(_ arguments: String...) -> XCUIApplication { launch(arguments) }

    func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
        app.launch()
        return app
    }

    func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Bilder dicht hintereinander, um Übergänge zu beurteilen.
    func burst(_ name: String) {
        for step in 1...8 { shoot("\(name)-\(step)") }
    }

    func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    func tapSquare(_ app: XCUIApplication, _ name: String) {
        let field = app.descendants(matching: .any)["feld-\(name)"]
        // Beim Öffnen der Partie richtet sich das Brett erst auf. Auf Bewegungen aus SwiftUI wartet XCTest nicht.
        var place = CGRect.null
        for _ in 0..<20 where place != field.frame { place = field.frame }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func waitForPiece(_ app: XCUIApplication, _ square: String, _ piece: String, timeout: TimeInterval = 5) {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "feld-\(square)", piece)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout), "\(piece) steht nicht auf \(square)")
    }

    func waitForStatus(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 60) {
        // Gibt der Computer Schach, steht das vor „dein Zug“.
        let labels = text == "Dein Zug" ? [text, "Schach, dein Zug"] : [text]
        let status = app.staticTexts.matching(NSPredicate(format: "identifier == 'status' AND label IN %@", labels)).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: timeout), "Status „\(text)“ kam nicht")
    }

    func play(_ app: XCUIApplication, _ from: String, _ to: String, _ piece: String) {
        tapSquare(app, from)
        tapSquare(app, to)
        waitForPiece(app, to, piece)
    }

    /// Der letzte Zug in Worten unter dem Brett.
    func lastMove(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    /// Zu sehen ist nur „Verbinden“ mit dem Bluetooth-Zeichen. Verdeckt hat den Knopf auch die Startseite.
    func tapConnectBoard(_ app: XCUIApplication) {
        let button = app.buttons.matching(NSPredicate(format: "label == 'Bluetooth-Schachbrett verbinden'")).allElementsBoundByIndex.first { $0.isHittable }
        guard let button else { return XCTFail("„Verbinden“ ist nicht zu sehen") }
        button.tap()
    }

    /// Status auf der Startseite, solange ein Brett verbunden ist. Antippen öffnet das Menü mit „Brett trennen“.
    func connectedBoard(_ app: XCUIApplication) -> XCUIElement { button(app, "Chessnut Simulator, Verbunden") }

    /// Bis das Brett verbunden ist und sich das Fenster von selbst geschlossen hat.
    func connectBoard(_ app: XCUIApplication, shot: String? = nil) {
        tapConnectBoard(app)
        let window = app.navigationBars["Bluetooth-Schachbrett"]
        // Das simulierte Brett ist sofort gefunden, dann ist das Fenster vielleicht schon wieder zu.
        let isShown = window.waitForExistence(timeout: 3)
        if let shot {
            XCTAssertTrue(isShown)
            sleep(1)
            shoot(shot)
        }
        XCTAssertTrue(window.waitForNonExistence(timeout: 20))
    }

    /// Rollt nach oben, bis das Element ganz zu sehen ist. Ganz unten gehört der Rand dem System: Dort gilt ein Element, das nur
    /// ein Stück hervorschaut, schon als antippbar, der Tipp ginge aber ins Leere. Ebenso unter festen Tasten, `bar` ist die oberste davon.
    func reveal(_ element: XCUIElement, in app: XCUIApplication, above bar: XCUIElement? = nil, swipes: Int = 4, velocity: XCUIGestureVelocity = .default) {
        for _ in 0..<swipes where !element.exists || !element.isHittable || element.frame.maxY > (bar?.frame.minY ?? app.frame.maxY - 40) {
            app.swipeUp(velocity: velocity)
        }
    }

    /// Alle Wege aus der Partie. Vor dem ersten Zug gibt es das Menü nicht, dort führt der gewöhnliche Knopf zurück.
    func openExits(_ app: XCUIApplication) {
        let menu = app.navigationBars.buttons["Beenden"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        XCTAssertTrue(button(app, "Später weiterspielen").waitForExistence(timeout: 5))
    }

    /// Die Partie bleibt gespeichert.
    func interruptGame(_ app: XCUIApplication) {
        openExits(app)
        button(app, "Später weiterspielen").tap()
    }

    func resign(_ app: XCUIApplication, _ answer: String = "Aufgeben") {
        openExits(app)
        button(app, "Aufgeben").tap()
        XCTAssertTrue(app.alerts.buttons[answer].waitForExistence(timeout: 5))
        app.alerts.buttons[answer].tap()
    }

    /// Nach dem Ende der Partie führt nichts mehr zurück, man schließt sie.
    func closeGame(_ app: XCUIApplication) {
        let close = app.navigationBars.buttons["Schließen"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
    }

    /// Über die Auswahl „Wo spielt ihr?“ zur Vorbereitung.
    func openTwoPlayer(_ app: XCUIApplication, _ way: String = "An diesem Gerät") {
        let start = button(app, "Zu zweit")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        reveal(start, in: app, velocity: .slow)
        start.tap()
        let row = button(app, way)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app, velocity: .slow)
        row.tap()
    }

    func openOnline(_ app: XCUIApplication) {
        openTwoPlayer(app, "Online")
        XCTAssertTrue(app.navigationBars["Online"].waitForExistence(timeout: 5))
    }

    func openReview(_ app: XCUIApplication) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hobbyspieler' AND label CONTAINS 'Elo 1500' AND label CONTAINS 'Verloren'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        // Ganz unten gehört der Rand dem System, ein Tipp auf eine halb sichtbare Zeile ginge ins Leere.
        for _ in 0..<4 where row.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        row.tap()
        waitForReview(app)
        sleep(1)
    }

    /// Kopfleiste auf der Seite einer Partie. Der Titel nennt den Tag: „Partie von heute“, „Partie vom 18. Dez.“.
    func gamePage(_ app: XCUIApplication) -> XCUIElement {
        app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Partie vo'")).firstMatch
    }

    /// Dieser Weg erscheint erst mit dem Fazit, und anders als „Mit dem Coach besprechen“ auch, wenn es nichts zu besprechen gibt.
    func waitForReview(_ app: XCUIApplication, timeout: TimeInterval = 180) {
        XCTAssertTrue(app.buttons["Vollständige Analyse"].waitForExistence(timeout: timeout))
    }

    /// Steht unter den Vergleichswerten, auf kleinen iPhones erst nach dem Rollen.
    func openFullAnalysis(_ app: XCUIApplication) {
        let link = app.buttons["Vollständige Analyse"]
        reveal(link, in: app, swipes: 8, velocity: .slow)
        link.tap()
    }

    /// Heißt je nach Güte des Zugs „Was wäre besser gewesen?“ oder „Was wäre noch besser gewesen?“.
    func betterQuestion(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Was wäre' AND label ENDSWITH 'besser gewesen?'")).firstMatch
    }

    /// Ein Zug, der statt des gespielten möglich war, mit seinen Werten.
    func alternative(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label MATCHES '.+, (Beste Wahl|Am häufigsten|Auch möglich), Bewertung.+'")).firstMatch
    }

    /// Blättert mit dem Coach bis zu einem Zug, zu dem man „Was wäre besser gewesen?“ fragen kann. Zu starken Zügen gibt es nichts Besseres,
    /// Fehler sind Aufgaben. Stockfish rechnet mit zwei Threads nie ganz gleich: Selten zählen alle vier Highlights als Fehler, dann wird neu ausgewertet.
    func goToRefinement(_ app: XCUIApplication) {
        let better = betterQuestion(app), next = app.buttons["Nächstes Highlight"]
        for attempt in 0..<3 {
            if attempt > 0 {
                app.terminate()
                app.launch()
                openReview(app)
                app.buttons["Mit dem Coach besprechen"].tap()
                XCTAssertTrue(next.waitForExistence(timeout: 5))
            }
            for _ in 0..<5 where !better.waitForExistence(timeout: 2) && next.exists { next.tap() }
            if better.exists { return }
        }
        XCTFail("In drei Auswertungen keine kleine Verbesserung")
    }

    /// Steht in der Reihe zwischen „Was wäre besser gewesen?“ und der letzten. Wie sie heißt, hängt davon ab, wie schwach der Zug war und was danach kam.
    func secondQuestion(_ app: XCUIApplication) -> XCUIElement {
        let reply = app.buttons.matching(NSPredicate(format: "label IN %@", ["Wie antwortet mein Gegner am besten?", "Wie kann mein Gegner das ausnutzen?"])).firstMatch
        return reply.exists ? reply : app.buttons["Woran hätte ich das erkannt?"]
    }

    /// Vor und zwischen den Fehlern kann eine kleine Verbesserung liegen, das kann von Auswertung zu Auswertung wechseln.
    func goToExercise(_ app: XCUIApplication) {
        let solution = app.buttons["Zeig die Lösung"]
        for _ in 0..<3 where !solution.waitForExistence(timeout: 3) { app.buttons["Nächstes Highlight"].tap() }
        XCTAssertTrue(solution.exists)
    }

    /// Überschrift der Titelkarte. Wie die App heißt, legt erst der Bau fest (`APP_NAME`).
    func welcome(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Willkommen bei .+")).firstMatch
    }

    /// Überspringen führt zum Einrichten, erst „Fertig“ schließt das Fenster.
    func skipIntroduction(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Intro überspringen"].waitForExistence(timeout: 20))
        app.buttons["Intro überspringen"].tap()
        XCTAssertTrue(app.staticTexts["Für dein erstes Spiel"].waitForExistence(timeout: 5))
        // „Fertig“ nimmt erst nach einem Moment Tipps an.
        sleep(2)
        app.buttons["Fertig"].tap()
        // Solange das Fenster ausblendet, fängt es Berührungen noch ab.
        XCTAssertTrue(app.buttons["Fertig"].waitForNonExistence(timeout: 5))
    }

    /// Jess oben auf der Seite „Coach“. Die Figur ist Zierde und deshalb nur über ihren Platz links neben der Begrüßung zu treffen.
    func tapJess(_ app: XCUIApplication) {
        let greeting = app.staticTexts["Hi, ich bin dein Coach"].frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: greeting.minX - 66, dy: greeting.midY)).tap()
    }

    func openSettingsPage(_ app: XCUIApplication, _ title: String) {
        // Beim Brett steht der Status mit in der Zeile.
        let row = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
        // Erst rollen: Auf kleinen iPhones gibt es die unteren Zeilen vorher noch gar nicht.
        if !row.waitForExistence(timeout: 2) { reveal(row, in: app) }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
    }

    /// Lichess und Chess.com stehen im Profil, hier über die Einstellungen erreicht.
    func openProfile(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        button(app, "Profil").tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))
    }

    func loadGames(_ app: XCUIApplication, from source: String, shot: String? = nil) {
        app.buttons["Importieren"].tap()
        XCTAssertTrue(app.buttons[source].waitForExistence(timeout: 5))
        if let shot {
            sleep(1)
            shoot(shot)
        }
        app.buttons[source].tap()
    }
}
