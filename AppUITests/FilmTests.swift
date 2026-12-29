import XCTest

/// Partie als Film: entsteht, spielt und lässt sich teilen.
final class FilmTests: UITestCase {
    @MainActor func testFilmAfterMate() throws {
        let line = "e2e4,e7e5,g1f3,d7d6,d2d4,c8g4,d4e5,g4f3,d1f3,d6e5,f1c4,g8f6,f3b3,d8e7,b1c3,c7c6,c1g5,b7b5,c3b5,c6b5,c4b5,b8d7,e1c1,a8d8,d1d7,d8d7,h1d1,e7e6,b5d7,f6d7,b3b8,d7b8"
        let app = launch(["-partie", line])
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weiterspielen'")).firstMatch.tap()
        play(app, "d1", "d8", "Weißer Turm")
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Partie als Film'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 20))
        shoot("film-angebot")
        tile.tap()
        XCTAssertTrue(app.buttons["Video teilen"].waitForExistence(timeout: 120))
        shoot("film-vorschau")
    }
}
