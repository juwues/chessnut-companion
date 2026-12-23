import XCTest

/// Läuft gegen echte Engines, aber simuliertes Brett (siehe App/Demo/Demo.swift).
@MainActor
final class CompanionUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
        app.launch()
        return app
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func tapSquare(_ app: XCUIApplication, _ name: String) {
        app.descendants(matching: .any)["feld-\(name)"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func waitForPiece(_ app: XCUIApplication, _ square: String, _ piece: String) {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "feld-\(square)", piece)).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "\(piece) steht nicht auf \(square)")
    }

    private func waitForStatus(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 60) {
        let status = app.staticTexts.matching(NSPredicate(format: "identifier == 'status' AND label == %@", text)).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: timeout), "Status „\(text)“ kam nicht")
    }

    /// Partie gegen Maia auf dem Bildschirm: Zug, Antwort, Tipp, Zurücknehmen, Aufgeben.
    func testPlayMaiaOnScreen() throws {
        let app = launch()
        XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
        shoot("01-start")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Gegen Maia").waitForExistence(timeout: 5))
        shoot("02-neue-partie")
        button(app, "Gegen Maia").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "e2")
        shoot("03-figur-gewaehlt")
        tapSquare(app, "e4")
        waitForPiece(app, "e4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Tipp").tap()
        XCTAssertTrue(button(app, "Mehr verraten").waitForExistence(timeout: 5))
        button(app, "Mehr verraten").tap()
        XCTAssertTrue(button(app, "Zug zeigen").waitForExistence(timeout: 5))
        button(app, "Zug zeigen").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sf3'")).firstMatch.waitForExistence(timeout: 5))
        shoot("04-tipp")
        button(app, "Schließen").tap()
        button(app, "Zurücknehmen").tap()
        waitForPiece(app, "e2", "weißer Bauer")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        button(app, "Mehr").tap()
        button(app, "Aufgeben").tap()
        app.alerts.buttons["Aufgeben"].tap()
        waitForStatus(app, "Verloren", timeout: 5)
        shoot("05-ergebnis")
    }

    /// Zug kommt vom Brett, der Gegnerzug leuchtet und wird angesagt.
    func testPlayOnBoard() throws {
        let app = launch("-boardMoves", "e2e4")
        XCTAssertTrue(app.staticTexts["Chessnut Simulator"].waitForExistence(timeout: 20))
        shoot("06-start-verbunden")
        button(app, "Neue Partie").tap()
        XCTAssertTrue(button(app, "Gegen Maia").waitForExistence(timeout: 5))
        button(app, "Gegen Maia").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        sleep(1)
        shoot("07-brett-leuchtet")
    }

    /// Stockfish wertet eine ganze Partie aus, danach Coach und Rückfrage.
    func testReview() throws {
        let app = launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Maia 1500' AND label CONTAINS 'Verloren'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        row.tap()
        let discuss = button(app, "Partie besprechen")
        XCTAssertTrue(discuss.waitForExistence(timeout: 180))
        shoot("08-auswertung")
        for _ in 0..<4 where !discuss.isHittable { app.swipeUp(velocity: .slow) }
        discuss.tap()
        let moment = app.buttons.matching(NSPredicate(format: "label CONTAINS 'b5 öffnet deinen König'")).firstMatch
        XCTAssertTrue(moment.waitForExistence(timeout: 10))
        for _ in 0..<4 where !moment.isHittable { app.swipeUp(velocity: .slow) }
        shoot("09-coach")
        moment.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '9... b5'")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shoot("10-lernmoment")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Letzte Partien"].waitForExistence(timeout: 5))
    }

    /// Hell und mit sehr großer Schrift muss alles lesbar und bedienbar bleiben.
    func testLightWithLargeText() throws {
        let app = launch("-hell", "-boardMoves", "e2e4", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let start = button(app, "Neue Partie")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        shoot("15-hell-start")
        if !start.isHittable { app.swipeUp() }
        start.tap()
        XCTAssertTrue(button(app, "Gegen Maia").waitForExistence(timeout: 5))
        shoot("16-hell-neue-partie")
        button(app, "Gegen Maia").tap()
        XCTAssertTrue(app.staticTexts["brettanweisung"].waitForExistence(timeout: 60))
        sleep(1)
        shoot("17-hell-partie")
    }

    func testSettingsAndStockfish() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.staticTexts["Maia-Modelle"].waitForExistence(timeout: 5))
        shoot("11-einstellungen")
        app.swipeUp()
        shoot("12-einstellungen-unten")
        app.navigationBars.buttons.firstMatch.tap()
        button(app, "Neue Partie").tap()
        app.buttons["Stockfish"].tap()
        XCTAssertTrue(button(app, "Gegen Stockfish").waitForExistence(timeout: 5))
        shoot("13-stockfish")
        button(app, "Gegen Stockfish").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "d2")
        tapSquare(app, "d4")
        waitForPiece(app, "d4", "weißer Bauer")
        waitForStatus(app, "Dein Zug")
        shoot("14-gegen-stockfish")
    }

    /// Erster Start: durch die Einführung bis zur Partiewahl, danach erscheint sie nur noch auf Wunsch.
    func testIntroduction() throws {
        let app = launch("-einfuehrung")
        XCTAssertTrue(app.staticTexts["Spiel am echten Brett"].waitForExistence(timeout: 20))
        shoot("30-einfuehrung-start")
        button(app, "Weiter").tap()
        let connect = button(app, "Verbinden")
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        connect.tap()
        XCTAssertTrue(button(app, "LEDs und Ton testen").waitForExistence(timeout: 5))
        shoot("31-einfuehrung-brett")
        button(app, "LEDs und Ton testen").tap()
        XCTAssertTrue(button(app, "Test läuft").waitForExistence(timeout: 2))
        XCTAssertTrue(button(app, "LEDs und Ton testen").waitForExistence(timeout: 10))
        button(app, "Weiter").tap()
        let level = button(app, "Ab und zu")
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        level.tap()
        shoot("32-einfuehrung-gegner")
        button(app, "Weiter").tap()
        XCTAssertTrue(app.staticTexts["Ich bin dein Coach"].waitForExistence(timeout: 5))
        shoot("33-einfuehrung-coach")
        button(app, "Erste Partie spielen").tap()
        XCTAssertTrue(button(app, "Gegen Maia 1200").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.staticTexts["Brett"].waitForExistence(timeout: 5))
        shoot("34-brettoptionen")
    }

    /// Alle gemeinsamen Komponenten, dunkel und hell. Zum Ansehen, geprüft wird nur, dass sie erscheinen.
    func testGallery() throws {
        for (name, arguments) in [("dunkel", []), ("hell", ["-hell"])] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-galerie", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"] + arguments
            app.launch()
            XCTAssertTrue(app.staticTexts["Gut gesehen"].waitForExistence(timeout: 20))
            shoot("20-galerie-\(name)")
            app.swipeUp(velocity: .slow)
            app.swipeUp(velocity: .slow)
            XCTAssertTrue(app.switches["Schalter an"].exists)
            shoot("21-galerie-\(name)-unten")
        }
    }
}
