import XCTest

/// Partie teilen: Video und Bild entstehen, der Film spielt auf Antippen, und alles steht ohne Rollen da.
final class FilmTests: UITestCase {
    /// Die Opernpartie bis kurz vor das Matt mit d1d8.
    private let line = "e2e4,e7e5,g1f3,d7d6,d2d4,c8g4,d4e5,g4f3,d1f3,d6e5,f1c4,g8f6,f3b3,d8e7,b1c3,c7c6,c1g5,b7b5,c3b5,c6b5,c4b5,b8d7,e1c1,a8d8,d1d7,d8d7,h1d1,e7e6,b5d7,f6d7,b3b8,d7b8"

    @MainActor func testFilmAfterMate() throws {
        let app = launch(["-wenige-bilder", "-partie", line])
        openFilm(app, "film-dunkel")
        checkFitsWithoutScrolling(app)
        button(app, "Film der Partie").tap()
        sleep(2)
        shoot("film-dunkel-laeuft")
        // Einmal bis zum Ende, dann steht wieder das Schlussbild da.
        sleep(16)
        shoot("film-dunkel-zu-ende")
        // Die Partie hinter dem Fenster hat ebenfalls ein „Mehr“, es ist verdeckt.
        app.navigationBars["Partie teilen"].buttons["Mehr"].tap()
        XCTAssertTrue(button(app, "Als PGN teilen").waitForExistence(timeout: 5))
        sleep(1)
        shoot("film-dunkel-mehr")
    }

    /// Eine ausgewertete Partie aus der Liste: das Zeichen in der Kopfleiste, dazu die Zeile mit Genauigkeit und Fehlern.
    @MainActor func testShareFromGameDetails() throws {
        let app = launch(["-wenige-bilder"])
        openReview(app)
        let share = app.navigationBars.buttons["Teilen"], more = app.navigationBars.buttons["Mehr"]
        XCTAssertLessThan(share.frame.midX, more.frame.midX)
        shoot("teilen-partiedetails")
        share.tap()
        XCTAssertTrue(app.buttons["Video teilen"].waitForExistence(timeout: 180))
        XCTAssertTrue(app.switches["Genauigkeit und Fehler"].exists)
        checkFitsWithoutScrolling(app)
        shoot("teilen-mit-genauigkeit")
    }

    /// Hell und mit sehr großer Schrift.
    @MainActor func testFilmInLightModeWithLargeText() throws {
        openFilm(launch(["-wenige-bilder", "-hell", "-partie", line, "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]), "film-hell-gross")
    }

    /// Eine Partie über Lichess: beide Schalter, und jeder zeigt sofort, was er ändert.
    @MainActor func testOptionsShowTheirEffect() throws {
        let app = launch(["-wenige-bilder", "-film-online"])
        XCTAssertTrue(app.buttons["Video teilen"].waitForExistence(timeout: 180))
        checkFitsWithoutScrolling(app)
        shoot("teilen-online")
        // Umlegen lässt sich nur der Schalter selbst, ein Tipp auf die Mitte der Zeile geht daneben. Mitten im Film führt er zurück zum Schlussbild, denn nur dort ändert sich etwas.
        button(app, "Film der Partie").tap()
        app.switches["Name des Gegners"].switches.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Film der Partie' AND label CONTAINS 'gegen anna_b'")).firstMatch.waitForExistence(timeout: 5))
        sleep(3)
        shoot("teilen-online-name")
        // Ohne Zahlen ist die Fläche unter dem Ergebnis niedriger. Das neue Video zeigt, dass alles neu gebaut ist.
        app.switches["Genauigkeit und Fehler"].switches.firstMatch.tap()
        sleep(3)
        shoot("teilen-online-ohne-zahlen")
        XCTAssertTrue(app.buttons["Video teilen"].waitForExistence(timeout: 180))
    }

    /// Das Video gelingt nicht: Das Bild bleibt, und man kann es noch einmal versuchen. Schrift so groß wie ohne Bedienungshilfen möglich.
    @MainActor func testFailedVideoKeepsThePicture() throws {
        let app = launch(["-wenige-bilder", "-film", "-film-scheitert", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        XCTAssertTrue(button(app, "Video entsteht").waitForExistence(timeout: 20))
        let height = button(app, "Video entsteht").frame.height
        // Das Bild wartet nicht auf das Video. Bis die Szene geladen ist, dauert es bei GitHub fast eine Minute.
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["Bild teilen"])
        waitForExpectations(timeout: 180)
        XCTAssertTrue(button(app, "Video entsteht").exists)
        XCTAssertGreaterThan(brightShare(of: app.images.matching(NSPredicate(format: "label BEGINSWITH 'Film der Partie'")).firstMatch), 0.04, "Beim Warten ist das Schlussbild nicht zu sehen")
        shoot("teilen-entsteht-xxxl")
        let again = app.buttons["Video noch einmal erstellen"]
        XCTAssertTrue(again.waitForExistence(timeout: 180))
        XCTAssertEqual(again.frame.height, height, accuracy: 1)
        XCTAssertTrue(app.buttons["Bild teilen"].isEnabled)
        shoot("teilen-gescheitert-xxxl")
        again.tap()
        XCTAssertTrue(button(app, "Video entsteht").waitForExistence(timeout: 5) || again.waitForExistence(timeout: 60))
    }

    /// „Video teilen“ wartet als gesperrte Hauptaktion, füllt sich und wird an Ort und Stelle zur fertigen.
    @MainActor func testVideoButtonFillsUp() throws {
        let app = launch(["-wenige-bilder", "-film-langsam", "-hell", "-film"])
        let waiting = button(app, "Video entsteht")
        XCTAssertTrue(waiting.waitForExistence(timeout: 20))
        XCTAssertFalse(waiting.isEnabled)
        let place = waiting.frame
        burst("teilen-fuellt")
        let ready = app.buttons["Video teilen"]
        XCTAssertTrue(ready.waitForExistence(timeout: 180))
        XCTAssertTrue(ready.isEnabled)
        XCTAssertEqual(ready.frame, place)
        sleep(1)
        shoot("teilen-fertig")
    }

    /// Film, Schalter und beide Knöpfe übereinander und ganz im Bild, die Knöpfe nebeneinander.
    @MainActor private func checkFitsWithoutScrolling(_ app: XCUIApplication) {
        let film = button(app, "Film der Partie").frame, video = app.buttons["Video teilen"].frame, picture = app.buttons["Bild teilen"].frame
        let options = app.switches["Genauigkeit und Fehler"]
        XCTAssertGreaterThanOrEqual(film.minY, app.navigationBars["Partie teilen"].frame.maxY - 1)
        XCTAssertLessThan(film.maxY, options.exists ? options.frame.minY : video.minY)
        if options.exists { XCTAssertLessThan(options.frame.maxY, video.minY) }
        XCTAssertEqual(video.midY, picture.midY, accuracy: 1)
        XCTAssertLessThan(video.maxY, app.frame.maxY)
        // Kleiner wäre der Text im Film kaum zu lesen.
        XCTAssertGreaterThan(film.width, app.frame.width * 0.8)
    }

    @MainActor private func openFilm(_ app: XCUIApplication, _ name: String) {
        XCTAssertTrue(button(app, "Weiterspielen").waitForExistence(timeout: 20))
        button(app, "Weiterspielen").tap()
        play(app, "d1", "d8", "weißer Turm")
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Partie teilen'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        // Bis das Konfetti gefallen und das Vorschaubild da ist.
        sleep(3)
        shoot("\(name)-schluss")
        for _ in 0..<3 where tile.frame.maxY > app.frame.maxY - 40 { app.swipeUp(velocity: .slow) }
        sleep(1)
        shoot("\(name)-angebot")
        tile.tap()
        XCTAssertTrue(button(app, "Video entsteht").waitForExistence(timeout: 10))
        sleep(1)
        shoot("\(name)-entsteht")
        // Allein das Laden der Szene dauert bei GitHub fast eine Minute.
        XCTAssertTrue(app.buttons["Video teilen"].waitForExistence(timeout: 180))
        shoot("\(name)-vorschau")
        let film = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Film der Partie'")).firstMatch
        // Gemessen: ohne Brett 0,01 durch Schrift und Icon, mit Brett je nach Stelle im Film 0,07 bis 0,12.
        XCTAssertGreaterThan(brightShare(of: film), 0.04, "Im Film ist kein Brett zu sehen")
    }

    /// Der Grund allein ist fast überall dunkel, nur in der Ecke mit dem Licht nicht. Die hellen Felder und weißen Figuren sind es nie.
    @MainActor private func brightShare(of element: XCUIElement) -> Double {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        let width = 72, height = 90
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Double(pixels.count { $0 > 190 }) / Double(pixels.count)
    }
}
