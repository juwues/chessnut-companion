import XCTest

/// Profil: Name, Spielstärke, Vorsatz und der Weg zu den Online-Plattformen.
@MainActor
final class ProfileTests: UITestCase {
    /// Anfangs weiß die App nichts über den Spieler. Was er im Profil einträgt, gilt in der ganzen App.
    func testNameAndStrength() throws {
        let app = launch()
        // In der Kopfleiste von iOS, nur dort folgt ihr Glas den Einstellungen des iPhones.
        let profile = app.navigationBars.buttons["Profil"]
        XCTAssertTrue(profile.waitForExistence(timeout: 20))
        XCTAssertTrue(app.navigationBars.buttons["Einstellungen"].exists)
        XCTAssertLessThan(profile.frame.maxX, app.buttons["Einstellungen"].frame.minX)
        shoot("160-start-ohne-name")
        profile.tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Noch nicht bekannt"].exists)
        sleep(1)
        shoot("161-profil-leer")
        let field = app.textFields["Dein Name"]
        field.tap()
        field.typeText("Mika\n")

        app.buttons["Spielstärke angeben"].tap()
        XCTAssertTrue(app.navigationBars["Wie stark spielst du?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Elo 1200"].exists)
        XCTAssertTrue(app.buttons["Übernehmen"].isHittable)
        sleep(1)
        shoot("162-spielstaerke")
        app.sliders["Stärke"].adjust(toNormalizedSliderPosition: 0.5)
        let chosen = button(app, "Elo 1").label
        XCTAssertNotEqual(chosen, "Elo 1200")
        app.buttons["Übernehmen"].tap()
        XCTAssertTrue(app.buttons["Spielstärke ändern"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'von dir angegeben'")).firstMatch.exists)
        reveal(app.staticTexts["Noch kein Vorsatz"], in: app)
        XCTAssertTrue(app.staticTexts["Noch kein Vorsatz"].exists)
        sleep(1)
        shoot("163-profil-ohne-vorsatz")
        // Von hier geht es gleich zur Partie, und der Computer-Gegner ist so stark wie angegeben.
        let play = app.buttons["Neue Partie"].firstMatch
        reveal(play, in: app)
        play.tap()
        XCTAssertTrue(app.buttons[chosen].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Profil, Mika"].waitForExistence(timeout: 5))
        shoot("164-start-mit-name")
        let two = app.buttons["Zu zweit"]
        XCTAssertTrue(two.waitForExistence(timeout: 5))
        reveal(two, in: app)
        two.tap()
        XCTAssertEqual(app.textFields["Dein Name, Weiß"].value as? String, "Mika")
    }

    /// Mit einigen Partien: geschätzte Stärke und ein Vorsatz, über die Einstellungen erreicht.
    func testEstimateAndResolution() throws {
        let app = launch("-verlauf", "-name", "Mika", "-online")
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        let row = app.buttons["Profil, Mika"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(1)
        shoot("165-einstellungen-profil")
        row.tap()
        XCTAssertTrue(app.staticTexts["Hobbyspieler"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'geschätzt aus deinen letzten 5\u{00A0}Partien'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Dein Vorsatz"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("166-profil-mit-vorsatz")
        let platforms = button(app, "Online-Plattformen")
        reveal(platforms, in: app)
        XCTAssertEqual(platforms.label, "Online-Plattformen, Verbunden mit Lichess")
        platforms.tap()
        XCTAssertTrue(app.buttons["Bei Lichess abmelden"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("167-online-plattformen")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5), "Zurück geht es dorthin, wo man herkam")
    }

    /// Ohne eigenen Namen steht der von Lichess da. Hell und mit sehr großer Schrift.
    func testKnownNameAndLargeText() throws {
        var app = launch("-online", "-hell")
        XCTAssertTrue(app.buttons["Profil, springer64"].waitForExistence(timeout: 20))
        shoot("168-hell-start-lichess-name")
        app.buttons["Profil, springer64"].tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'dein Name bei Lichess, springer64.'")).firstMatch.exists)
        sleep(1)
        shoot("169-hell-profil")
        app.terminate()

        app = launch("-hell", "-verlauf", "-name", "Maximiliane-Charlotte", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let profile = button(app, "Profil")
        XCTAssertTrue(profile.waitForExistence(timeout: 20))
        XCTAssertLessThan(profile.frame.maxX, app.buttons["Einstellungen"].frame.minX)
        shoot("170-grosse-schrift-start")
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("171-grosse-schrift-einstellungen")
        button(app, "Profil").tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("172-grosse-schrift-profil")
        let change = app.buttons["Spielstärke ändern"]
        reveal(change, in: app)
        change.tap()
        XCTAssertTrue(app.buttons["Übernehmen"].waitForExistence(timeout: 5))
        sleep(1)
        shoot("173-grosse-schrift-spielstaerke")
        app.buttons["Schließen"].tap()
        app.swipeUp()
        sleep(1)
        shoot("174-grosse-schrift-vorsatz")
    }
}
