import XCTest

/// Nur zum Messen auf diesem Branch, kommt nicht nach main.
@MainActor
final class GlassProbeTests: UITestCase {
    /// Der Weg, auf dem eigenes Glas abstürzte (#138): Partien, Import von Chess.com, zurück, Einstellungen.
    func testSystemGlass() throws { try loop() }
    func testOwnGlass() throws { try loop("-eigenesglas") }

    private func loop(_ extra: String...) throws {
        let app = launch(extra)
        for round in 0..<4 {
            XCTAssertTrue(button(app, "Neue Partie").waitForExistence(timeout: 20))
            let all = app.buttons["Alle"]
            for _ in 0..<4 where !all.exists || all.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
            all.tap()
            XCTAssertTrue(app.buttons["Importieren"].waitForExistence(timeout: 5))
            loadGames(app, from: "Von Chess.com")
            if round == 0 {
                let field = app.textFields["Name bei Chess.com"]
                XCTAssertTrue(field.waitForExistence(timeout: 5))
                field.tap()
                field.typeText("springer_64")
                app.buttons["Partien suchen"].tap()
            }
            XCTAssertTrue(app.staticTexts["Welche Partie möchtest du auswerten?"].waitForExistence(timeout: 20))
            app.buttons["Schließen"].tap()
            app.navigationBars.buttons.firstMatch.tap()
            for name in ["Einstellungen", "Profil"] {
                XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 10))
                app.buttons[name].tap()
                XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10))
                app.navigationBars.buttons.firstMatch.tap()
            }
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    func testFilm() throws {
        for extra in [["-partie", "e2e4,d7d5", "-name", "Mika"], ["-partie", "e2e4,d7d5", "-verlauf", "-hell"]] {
            let app = launch(extra)
            let style = extra.contains("-hell") ? "hell" : "dunkel"
            XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
            sleep(2)
            shoot("start-\(style)")
            app.swipeUp(velocity: .slow)
            sleep(1)
            shoot("start-gerollt-\(style)")
            app.swipeDown()
            sleep(1)
            app.buttons["Einstellungen"].tap()
            sleep(2)
            app.navigationBars.buttons.firstMatch.tap()
            sleep(2)
            button(app, "Profil").tap()
            sleep(2)
            app.navigationBars.buttons.firstMatch.tap()
            sleep(2)
            button(app, "Weiterspielen").tap()
            sleep(3)
            shoot("partie-\(style)")
            app.navigationBars.buttons.firstMatch.tap()
            sleep(2)
        }
    }
}
