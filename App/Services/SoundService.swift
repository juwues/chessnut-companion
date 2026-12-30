import AVFoundation
import PlaySession

/// Spielt die Klänge der App ab. Sie sind Beiwerk: Bei stummgeschaltetem Gerät bleibt es still, und Musik läuft weiter.
@MainActor
final class SoundService: SoundOutput {
    // Klingen auch vom Sperrbildschirm, dort spielt iOS die Dateien selbst ab.
    nonisolated static let winFile = "win-1.wav"
    nonisolated static let nudgeFile = "nudge-1.wav"

    private let player = Player()

    init() { Self.prepareSession() }

    func play(_ cue: SoundCue) { Task { await player.play(cue) } }

    /// So steht die Tonausgabe, solange niemand spricht. iOS kennt nur eine für die ganze App, `SpeechService` leiht sie sich.
    static func prepareSession() {
        Log.attempt("Tonausgabe vorbereiten") { try AVAudioSession.sharedInstance().setCategory(.ambient) }
    }

    /// `move-1.wav`, `move-2.wav` und so weiter, erzeugt von `scripts/sounds.py`.
    nonisolated static func takes(of cue: SoundCue) -> [AVAudioPlayer] {
        (1...3).compactMap { Bundle.main.url(forResource: "\(cue.rawValue)-\($0)", withExtension: "wav") }.compactMap { url in
            Log.attempt("Klang laden") { try AVAudioPlayer(contentsOf: url) }
        }
    }

    /// Abseits der Oberfläche, denn beim ersten Klang lässt iOS auf sich warten, und dann ruckelte die Figur.
    private actor Player {
        private var takes: [SoundCue: [AVAudioPlayer]] = [:]
        private var last: AVAudioPlayer?

        func play(_ cue: SoundCue) {
            let takes = takes[cue] ?? SoundService.takes(of: cue)
            self.takes[cue] = takes
            // Zweimal genau derselbe Klang hintereinander klänge nach Maschine.
            guard let take = takes.filter({ $0 !== last }).randomElement() ?? takes.first else { return }
            last = take
            take.currentTime = 0
            take.play()
        }
    }
}
