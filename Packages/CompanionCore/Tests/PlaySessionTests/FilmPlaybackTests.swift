import ChessDomain
import Foundation
import PlaySession
import Testing

struct FilmPlaybackTests {
    private let now = Date(timeIntervalSinceReferenceDate: 0)
    private let reel: MoveReel

    init() throws {
        reel = MoveReel(game: try ChessGame(moves: ["f2f3", "e7e5", "g2g4", "d8h4"].compactMap(ChessMove.init(uci:))))
    }

    @Test func showsTheClosingPictureUntilStarted() {
        let playback = FilmPlayback()
        #expect(!playback.isRunning)
        #expect(playback.time(in: reel, at: now) == reel.still && playback.time(in: reel, at: now + 100) == reel.still)
    }

    @Test func runsOnceFromTheBeginning() {
        var playback = FilmPlayback()
        playback.toggle(in: reel, at: now)
        #expect(playback.isRunning)
        // Die Uhr der Ansicht kann dem Antippen ein wenig hinterherhinken.
        #expect(playback.time(in: reel, at: now - 0.01) == 0 && playback.time(in: reel, at: now + 1) == 1)
        #expect(playback.time(in: reel, at: now + 100) == reel.duration)
        playback.rest()
        #expect(!playback.isRunning && playback.time(in: reel, at: now + 100) == reel.still)
    }

    @Test func pausesAndContinues() {
        var playback = FilmPlayback()
        playback.toggle(in: reel, at: now)
        playback.toggle(in: reel, at: now + 1)
        #expect(!playback.isRunning && playback.time(in: reel, at: now + 50) == 1)
        playback.toggle(in: reel, at: now + 50)
        #expect(playback.isRunning && playback.time(in: reel, at: now + 50.5) == 1.5)
    }

    @Test func startsOverAfterTheClosingPicture() {
        var playback = FilmPlayback()
        playback.toggle(in: reel, at: now)
        playback.toggle(in: reel, at: now + reel.still + 0.5)
        #expect(playback == FilmPlayback())
    }
}
