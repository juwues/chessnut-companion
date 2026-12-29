import AVFoundation
import PlaySession
import SwiftUI

/// Liest mit der Stimme des iPhones vor. Das läuft auf dem Gerät und braucht kein Netz.
@MainActor
final class SpeechService: NSObject, SpeechOutput {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: (utterance: ObjectIdentifier, done: CheckedContinuation<Void, Never>)?
    private var hasSession = false

    /// Wer in den iOS-Einstellungen eine bessere deutsche Stimme geladen hat, hört sie auch hier.
    private lazy var voice: AVSpeechSynthesisVoice? = {
        let best = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "de-DE" && $0.quality != .default && $0.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice]) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        return best ?? AVSpeechSynthesisVoice(language: "de-DE")
    }()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) async {
        // Zwei Stimmen gleichzeitig versteht niemand.
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(text).post()
            try? await Task.sleep(for: .milliseconds(700 + 60 * text.count))
            return
        }
        activate()
        // Gibt iOS den Ton im Hintergrund nicht frei, käme auch nie die Meldung, dass der Satz zu Ende ist.
        guard hasSession || UIApplication.shared.applicationState != .background else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        await withCheckedContinuation { done in
            current = (ObjectIdentifier(utterance), done)
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        // Hatte der Satz noch nicht begonnen, meldet iOS den Abbruch nicht immer.
        if let current { finish(current.utterance) }
    }

    func rest() {
        guard hasSession else { return }
        hasSession = false
        let session = AVAudioSession.sharedInstance()
        Log.attempt("Tonausgabe freigeben") { try session.setActive(false, options: .notifyOthersOnDeactivation) }
        // Sonst wären danach auch die Klänge bei stummgeschaltetem Gerät zu hören.
        SoundService.prepareSession()
    }

    /// Auch bei stummgeschaltetem iPhone zu hören, denn das Ansagen hat man eigens eingeschaltet. Musik wird so lange leiser.
    private func activate() {
        guard !hasSession else { return }
        let done: Void? = Log.attempt("Tonausgabe einschalten") {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true)
        }
        hasSession = done != nil
    }

    private func finish(_ utterance: ObjectIdentifier) {
        guard let current, current.utterance == utterance else { return }
        self.current = nil
        current.done.resume()
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finish(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finish(id) }
    }
}
