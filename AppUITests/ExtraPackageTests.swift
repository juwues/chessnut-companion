import XCTest

/// Grenze für Nachfragen, Fenster zum Freischalten und Brettdesigns. Ohne Startargument gibt es kein Paket und keine Grenze.
@MainActor
final class ExtraPackageTests: UITestCase {
    private let next = "Wie ginge es dann weiter?"
    private let largeType = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    /// Der übliche Weg eines Testers: Schließen ändert nichts, und nach dem Freischalten beantwortet Jess genau die angetippte Frage.
    func testTesterUnlocksInTheMiddleOfATalk() throws {
        let app = launch("-tester", "-partie", "f2f3,e7e5")
        askUntilLocked(app)
        let pill = app.buttons["\(next), gesperrt"]
        shoot("95-dunkel-gesperrte-frage")
        pill.tap()
        XCTAssertTrue(app.staticTexts["Mehr Tipps, neue Brettdesigns"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Kauf wiederherstellen"].exists)
        sleep(1)
        shoot("95-dunkel-paket-tester")
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mehr Tipps, neue Brettdesigns"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(pill.isHittable, "Ohne Freischalten bleibt alles, wie es war")
        XCTAssertTrue(button(app, "Weiter").isEnabled)
        pill.tap()
        app.buttons["Als Tester kostenlos freischalten"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Danke! Das Zusatzpaket ist freigeschaltet."].waitForExistence(timeout: 5))
        shoot("95-dunkel-freigeschaltet")
        XCTAssertTrue(app.descendants(matching: .any)["coach-nachricht-4"].waitForExistence(timeout: 10), "Jess antwortet ohne weiteren Tipp")
        XCTAssertFalse(pill.exists)
        sleep(1)
        shoot("95-dunkel-antwort")
    }

    /// Kaufen aus den Einstellungen, hell. Danach steht dort nur noch, dass es freigeschaltet ist.
    func testPurchaseFromCoachPage() throws {
        let app = launch("-verkauf", "-hell")
        openCoachPage(app)
        let offer = button(app, "Zusatzpaket ansehen")
        reveal(offer, in: app)
        shoot("96-hell-coach-seite")
        offer.tap()
        let buy = button(app, "Freischalten für")
        XCTAssertTrue(buy.waitForExistence(timeout: 5))
        app.buttons["Kauf wiederherstellen"].tap()
        XCTAssertTrue(app.staticTexts["Mit deinem Apple Account wurde das Paket noch nicht gekauft."].waitForExistence(timeout: 5))
        sleep(1)
        shoot("96-hell-paket-kauf")
        buy.tap()
        XCTAssertTrue(app.staticTexts["Freigeschaltet"].waitForExistence(timeout: 10))
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5))
        sleep(1)
        shoot("96-hell-coach-seite-danach")
    }

    /// Ohne Netz lässt sich der Preis noch einmal laden, und auch bei sehr großer Schrift ist alles zu erreichen.
    func testOfferWithoutAppStoreInLargeType() throws {
        let app = launch(["-verkauf", "-ohne-app-store"] + largeType)
        openCoachPage(app)
        let offer = button(app, "Zusatzpaket ansehen")
        reveal(offer, in: app, swipes: 8)
        shoot("97-gross-coach-seite")
        offer.tap()
        XCTAssertTrue(app.staticTexts["Der App Store antwortet gerade nicht."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Noch einmal"].isHittable)
        XCTAssertTrue(app.buttons["Kauf wiederherstellen"].isHittable)
        sleep(1)
        shoot("97-gross-paket-ohne-app-store")
    }

    /// Gesperrte Bretter sind nur Vorschau. Nach dem Freischalten gilt das zuletzt angesehene überall.
    func testBoardStyles() throws {
        let app = launch("-tester", "-partie", "e2e4,e7e5")
        openBoardStyles(app)
        XCTAssertTrue(app.buttons["Grün"].isSelected)
        shoot("98-dunkel-bretter-gruen")
        for name in ["Schiefer", "Mooreiche", "Nussbaum"] {
            app.buttons["\(name), gesperrt"].tap()
            XCTAssertTrue(app.staticTexts["Du siehst eine Vorschau. \(name) gehört zum Zusatzpaket."].waitForExistence(timeout: 5))
            sleep(1)
            shoot("98-dunkel-bretter-\(name)")
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Brettdesign, Grün"].waitForExistence(timeout: 5), "Nur angesehen ändert nichts")
        openSettingsPage(app, "Brettdesign")
        app.buttons["Schiefer, gesperrt"].tap()
        button(app, "Zusatzpaket ansehen").tap()
        app.buttons["Als Tester kostenlos freischalten"].tap()
        XCTAssertTrue(app.staticTexts["Mehr Tipps, neue Brettdesigns"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Schiefer"].isSelected)
        XCTAssertFalse(button(app, "Zusatzpaket ansehen").exists)
        for (name, shot) in [("Schiefer", "schiefer"), ("Nussbaum", "nussbaum"), ("Mooreiche", "mooreiche")] {
            app.buttons[name].tap()
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["Brettdesign, \(name)"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
            if name == "Schiefer" { shoot("98-start-\(shot)") }
            button(app, "Weiterspielen").tap()
            waitForStatus(app, "Dein Zug")
            tapSquare(app, "g1")
            sleep(1)
            shoot("98-partie-\(shot)")
            app.navigationBars.buttons.firstMatch.tap()
            openBoardStyles(app)
        }
    }

    func testBoardStylesLightAndLarge() throws {
        for (name, arguments) in [("hell", ["-hell"]), ("gross", largeType)] {
            let app = launch(["-tester"] + arguments)
            openBoardStyles(app)
            reveal(app.buttons["Mooreiche, gesperrt"], in: app)
            app.buttons["Mooreiche, gesperrt"].tap()
            reveal(button(app, "Zusatzpaket ansehen"), in: app)
            sleep(1)
            shoot("99-\(name)-bretter")
            button(app, "Zusatzpaket ansehen").tap()
            XCTAssertTrue(app.buttons["Als Tester kostenlos freischalten"].waitForExistence(timeout: 5))
            sleep(1)
            shoot("99-\(name)-paket-tester")
            app.terminate()
        }
    }

    // MARK: - Handgriffe

    /// Nach g4 steht das Matt fest. So kommen dieselben Fragen, egal welchen besseren Zug die Engine findet.
    private func askUntilLocked(_ app: XCUIApplication) {
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        waitForStatus(app, "Dein Zug")
        tapSquare(app, "g2")
        tapSquare(app, "g4")
        XCTAssertTrue(app.buttons["coach-meldung"].waitForExistence(timeout: 30))
        app.buttons["coach-meldung"].tap()
        for question in ["Wie macht er das?", "Und was wäre besser?"] {
            XCTAssertTrue(app.buttons[question].waitForExistence(timeout: 10), "„\(question)“ ist frei")
            app.buttons[question].tap()
        }
        XCTAssertTrue(app.buttons["\(next), gesperrt"].waitForExistence(timeout: 10))
        sleep(1)
    }

    private func openCoachPage(_ app: XCUIApplication) {
        openSettings(app)
        openSettingsPage(app, "Coach Jess")
    }

    private func openBoardStyles(_ app: XCUIApplication) {
        openSettings(app)
        openSettingsPage(app, "Brettdesign")
    }

    private func openSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Einstellungen"].waitForExistence(timeout: 20))
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
    }
}
