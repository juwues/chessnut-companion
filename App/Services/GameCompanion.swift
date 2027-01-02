import ActivityKit
import ChessDomain
import Observation
import PlaySession
import UIKit

/// Begleitet die laufende Partie, auch wenn die App nicht zu sehen ist: sagt an, lässt Züge, den Live-Coach und den Sieg klingen, hält die Live-Aktivität aktuell und meldet Rechenzeit an.
/// Bildschirme taugen dafür nicht, denn SwiftUI aktualisiert sie im Hintergrund nicht.
@MainActor @Observable
final class GameCompanion {
    var isInForeground = true

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let hub: BoardHub
    @ObservationIgnored private let narrator: Narrator
    @ObservationIgnored private let sounds: SoundEffects
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var followed: UUID?

    init(settings: AppSettings, hub: BoardHub, narrator: Narrator, sounds: SoundEffects) {
        self.settings = settings
        self.hub = hub
        self.narrator = narrator
        self.sounds = sounds
        // Wurde die App beendet, steht auf dem Sperrbildschirm vielleicht noch eine Partie, die niemand mehr weiterführt.
        Task { await LiveActivity.clear() }
    }

    /// `nil`, sobald die Partie verlassen ist.
    func follow(_ session: GameSession?) {
        tasks.forEach { $0.cancel() }
        tasks = []
        let last = followed
        followed = session?.id
        guard let session else {
            narrator.follow(nil)
            sounds.follow(nil)
            // Nur ihre eigene, denn die nächste Partie kann inzwischen begonnen haben.
            if let last { Task { await LiveActivity.clear { $0 == last } } }
            return
        }
        tasks = [
            Task { [narrator] in
                for await narration in Observations({ self.narration(of: session) }) where !Task.isCancelled { narrator.follow(narration) }
            },
            Task { [sounds] in
                for await state in Observations({ self.soundState(of: session) }) where !Task.isCancelled {
                    sounds.follow(state.moment, isAudible: state.isInForeground)
                }
            },
            Task {
                var time = BackgroundTime()
                for await isBusy in Observations({ session.isBusy }) where !Task.isCancelled { time.isNeeded = isBusy }
                time.isNeeded = false
            },
            Task {
                var activity = LiveActivity(game: session.id)
                for await state in Observations({ self.liveState(of: session) }) where !Task.isCancelled {
                    await activity.show(state.game, isInForeground: state.isInForeground, ringsForWin: state.ringsForWin)
                }
            },
        ]
    }

    /// `nil`, solange nichts angesagt wird. Beim Aufbauen hat der letzte Zug noch nichts zu bedeuten.
    private func narration(of session: GameSession) -> Narration? {
        let parts = settings.readAloud.intersection(session.readable)
        return !parts.isEmpty && session.phase != .settingUp && !hub.isSettingUp ? session.narration.only(parts) : nil
    }

    private struct SoundState: Equatable, Sendable {
        let moment: SoundMoment
        let isInForeground: Bool
    }

    private func soundState(of session: GameSession) -> SoundState {
        SoundState(moment: session.soundMoment(isAtBoard: isAtBoard, reads: settings.readAloud, isStill: UIAccessibility.isReduceMotionEnabled), isInForeground: isInForeground)
    }

    private var isAtBoard: Bool {
        switch hub.state {
        case .connected, .reconnecting: true
        default: false
        }
    }

    private struct LiveState: Equatable, Sendable {
        let game: LiveGame?
        let isInForeground: Bool
        /// Ein Sieg am Brett ist auch bei gesperrtem Bildschirm zu hören.
        let ringsForWin: Bool
    }

    /// Nur am Brett geht es ohne Bildschirm weiter. Züge vom anderen Gerät kommen über das Netz und wecken die App nicht.
    private func liveState(of session: GameSession) -> LiveState {
        LiveState(game: isAtBoard && session.remote == nil ? session.liveGame : nil, isInForeground: isInForeground,
                  ringsForWin: settings.playsSounds && session.isWonHere)
    }
}

/// Die Live-Aktivität einer Partie. Beginnen darf sie nur, solange die App zu sehen ist, ändern und beenden immer.
@MainActor
private struct LiveActivity {
    let game: UUID
    private var id: String?
    private var shown: LiveGame?

    init(game: UUID) { self.game = game }

    mutating func show(_ state: LiveGame?, isInForeground: Bool, ringsForWin: Bool) async {
        guard let state, !(state.isOver && isInForeground) else {
            // Wer das Ergebnis in der App sieht, braucht es nicht noch einmal auf dem Sperrbildschirm.
            await Self.clear { [game] in $0 == game }
            id = nil
            shown = nil
            return
        }
        guard state != shown else { return }
        let content = ActivityContent(state: state, staleDate: state.timeIsUp)
        if let id {
            if state.isOver {
                // `end` kann sich nicht bemerkbar machen, deshalb kommt der Klang mit einer letzten Änderung davor.
                if ringsForWin { await Self.update(id, with: content, alert: state, sound: .named(SoundService.winFile)) }
                await Self.end(id, with: content)
            } else {
                // Der Hinweis hilft nur, solange der Gegner wartet, also gleich melden.
                await Self.update(id, with: content, alert: state.isFromCoach && shown?.isFromCoach == false && !isInForeground ? state : nil,
                                  sound: .named(SoundService.nudgeFile))
            }
            shown = state
        } else if isInForeground, !state.isOver, ActivityAuthorizationInfo().areActivitiesEnabled {
            // Zuerst beginnen, dann aufräumen: Wer das iPhone gleich nach dem Start sperrt, bekäme sonst keine.
            id = Log.attempt("Live-Aktivität beginnen") { try Activity.request(attributes: GameActivity(game: game), content: content).id }
            if id != nil { shown = state }
            await Self.clear { [game] in $0 != game }
        }
    }

    nonisolated static func clear(where isOutdated: @Sendable (_ game: UUID) -> Bool = { _ in true }) async {
        for activity in Activity<GameActivity>.activities where isOutdated(activity.attributes.game) { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private nonisolated static func update(_ id: String, with content: ActivityContent<LiveGame>, alert: LiveGame?, sound: AlertConfiguration.AlertSound) async {
        let alert = alert.map { AlertConfiguration(title: "\($0.title)", body: "\($0.detail ?? "")", sound: sound) }
        await Activity<GameActivity>.activities.first { $0.id == id }?.update(content, alertConfiguration: alert)
    }

    /// Das Ergebnis bleibt noch eine Weile stehen.
    private nonisolated static func end(_ id: String, with content: ActivityContent<LiveGame>) async {
        await Activity<GameActivity>.activities.first { $0.id == id }?.end(content, dismissalPolicy: .after(.now + 15 * 60))
    }
}

/// Hält die App im Hintergrund wach, bis der Gegner gezogen hat. Ohne Anmeldung hielte iOS sie womöglich mitten im Rechnen an.
@MainActor
private struct BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    var isNeeded = false {
        didSet {
            guard isNeeded != oldValue else { return }
            if isNeeded { begin() } else { end(task) }
        }
    }

    private mutating func begin() {
        let holder = Holder()
        task = UIApplication.shared.beginBackgroundTask(withName: "Zug des Gegners") { UIApplication.shared.endBackgroundTask(holder.task) }
        holder.task = task
    }

    private func end(_ task: UIBackgroundTaskIdentifier) {
        Task {
            // LEDs, Ton und Live-Aktivität sind noch unterwegs.
            try? await Task.sleep(for: .seconds(2))
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    @MainActor private final class Holder { var task = UIBackgroundTaskIdentifier.invalid }
}
