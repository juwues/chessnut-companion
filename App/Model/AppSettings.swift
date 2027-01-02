import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Observation
import PlaySession
import SwiftUI

enum SideChoice: String, CaseIterable, Codable {
    /// Von Partie zu Partie getauscht, damit sich die Frage meist gar nicht stellt.
    case alternating
    case white, black, random

    /// Gegen einen Menschen am anderen Gerät. Bei Lichess lost der Server, einen Wechsel kennt er nicht.
    static let remote: [SideChoice] = [.random, .white, .black]

    var title: String {
        switch self {
        case .alternating: "Im Wechsel"
        case .white: "Weiß"
        case .random: "Zufall"
        case .black: "Schwarz"
        }
    }

    /// `next`: wer beim Wechsel an der Reihe ist. `nil`, solange noch gelost wird.
    func fixed(next: Side? = nil) -> Side? {
        switch self {
        case .alternating: next
        case .white: .white
        case .black: .black
        case .random: nil
        }
    }
}

enum OnlineWay: String, Codable { case seek, link, name }

enum Appearance: String, CaseIterable, Codable {
    case dark, light, system

    var title: String {
        switch self {
        case .dark: "Dunkel"
        case .light: "Hell"
        case .system: "Wie System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

/// Einstellungen des Nutzers. Zugangsdaten liegen nicht hier, sondern in der Keychain.
/// Wer eine ergänzt, nennt hier Schlüssel und Vorgabe, mehr braucht es nicht.
@MainActor
final class AppSettings: Observable {
    /// Bevorzugte Engine samt Maia-Modell, dazu die zuletzt gespielte Stärke.
    /// Die Vorgabe ist für Gelegenheitsspieler und passt zu „Ab und zu“ in der Einführung.
    @Setting("game.opponentChoice") var opponentChoice = OpponentChoice(.maia(.small, elo: 1200))
    var opponent: OpponentConfig {
        get { opponentChoice.config }
        set { opponentChoice = OpponentChoice(newValue) }
    }
    /// Wie du online zuletzt zu deinem Gegner gekommen bist.
    @Setting("online.way") var onlineWay = OnlineWay.name
    /// Zuletzt herausgefordert.
    @Setting("online.friend") var friendName = ""
    /// Farbe gegen einen Freund, bei der Suche lost Lichess immer.
    @Setting("online.side") var onlineSide = SideChoice.random
    /// Online gibt es immer eine Bedenkzeit, deshalb getrennt von `timeControl`.
    @Setting("online.timeControl") var onlineTimeControl = TimeControl.onlineStandard
    @Setting("online.rated") var playsRated = false
    /// Farbe gegen den Computer.
    @Setting("game.side") var side = SideChoice.alternating
    /// Wie du heißt, einzugeben im Profil oder wo ihr zu zweit spielt.
    @Setting("two.ownName") var ownName = ""
    /// Fehlt, solange du nichts angegeben hast. Was die App daraus und aus deinen Partien schätzt, steht in `AppModel.strength`.
    @Setting("player.strength") var statedStrength: StatedStrength? = nil
    /// Zu zweit am selben Brett: der Name deines Mitspielers und deine Farbe.
    @Setting("two.partnerName") var partnerName = ""
    @Setting("two.side") var sideForTwo = Side.white
    /// Wie ihr vor dem Bildschirm sitzt, und ob sich das Brett nebeneinander zu dem dreht, der zieht.
    @Setting("two.seating") var seating = Seating.beside
    @Setting("two.turnsBoard") var turnsBoard = true
    /// An zwei iPhones die Farbe dessen, der einlädt.
    @Setting("two.invitingSide") var invitingSide = SideChoice.random
    /// Wer dort Coach und Tipps verwenden darf. Anfangs niemand, denn der andere sieht sie nicht.
    @Setting("two.phones.help") var helpAtTwoPhones = CoachAudience.nobody
    /// So viele Tipps und Coach-Meldungen bekommt zu zweit jeder höchstens, an einem wie an zwei Geräten. `nil` ohne Grenze.
    @Setting("two.helpLimit") var helpLimit: Int? = nil
    /// Gehört zur Engine in `opponentChoice`. Spielt einmal die andere, hat sie ihr eigenes (`ThinkTime`).
    @Setting("game.pace") var opponentPace = OpponentPace.natural
    /// Schachuhr für neue Partien, `nil` ohne Limit.
    @Setting("game.timeControl") var timeControl: TimeControl? = nil
    @Setting("board.legalTargets") var showsLegalTargets = false
    @Setting("board.blink") var blinksOpponentMove = false
    /// Wie die App das Brett zeigt, während am echten gespielt wird. Ohne Brett ist es immer flach.
    @Setting("board.in3D") var showsBoardIn3D = true
    @Setting("board.tones") var playsBoardTones = false
    @Setting("spoken") var readAloud: ReadAloud = []
    /// Klänge der App, nicht zu verwechseln mit den Tönen des Bretts.
    @Setting("app.sounds") var playsSounds = true
    /// Partien, die nach dem Laden auf dem Brett geblieben sind.
    @Setting("board.keptGames") var keptOnBoard = 0
    @Setting("board.remember") var remembersBoard = false
    /// Diese Modelle waren schon einmal verbunden, ihre Prüfung ist also angeboten.
    @Setting("board.met") var metBoards: Set<BoardModel> = []
    /// In den Einstellungen des Geräts wird gerade Bluetooth erlaubt, danach geht die Suche weiter.
    @Setting("board.resumeSearch") var resumesBoardSearch = false
    @Setting("lichess.upload") var uploadsToLichess = true
    /// Öffentlicher Name bei Chess.com, ein Zugang gehört nicht dazu.
    @Setting("chesscom.name") var chessComName: String? = nil
    @Setting("app.appearance") var appearance = Appearance.dark
    /// Meldet sich nach schwachen Zügen von selbst.
    @Setting("coach.live") var liveCoach = true
    /// Ob die Meldungen ihn eher stören, siehe `asksAboutLiveCoach(after:)`.
    @Setting("coach.habit") private var nudgeHabit = NudgeHabit()
    /// Zu zweit getrennt und anfangs aus: Dort liest der andere mit.
    @Setting("coach.two") var coachForTwo = CoachAudience.nobody
    /// Partien, in denen man Jess ohne das Zusatzpaket beliebig viel fragen kann.
    @Setting("coach.allowance") var coachAllowance = CoachAllowance()
    /// Was zuletzt freigeschaltet war, damit es beim Start sofort gilt.
    @Setting("package.state") var packageState = ExtraPackage.State()
    /// Gewähltes Brett. Zu sehen ist `AppModel.boardStyle`.
    @Setting("app.boardStyle") var boardStyle = BoardStyle.green
    /// Ob klar ist, dass Jess der Coach ist. Sonst stellt sich Jess beim ersten Gespräch vor.
    @Setting("coach.introduced") var knowsJess = false
    @Setting("app.introSeen") var hasSeenIntro = false
    /// Karten, die beim ersten Mal etwas erklären, kommen kein zweites Mal.
    @Setting("app.explained") var explained: Set<Explainer> = []
    /// Was nach einem Update schon gemeldet ist. Fehlt, bis die App das erste Mal mit dieser Fassung startet.
    @Setting("app.news") var news: ReleaseNews? = nil
    /// Wann die App zuletzt in den Hintergrund ging. Fehlt, wenn man sie danach selbst beendet hat.
    @Setting("app.lastUse") var lastUse: Date? = nil
    /// Was Löschen bedeutet, steht nur beim ersten Mal dabei.
    @Setting("app.deletionSeen") var hasSeenDeletion = false

    /// Du sagst selbst, wie stark du spielst. Der passende Computer-Gegner ist dann so stark wie du.
    func state(strength elo: Int) {
        statedStrength = StatedStrength(elo: elo)
        opponentChoice.wish = elo
    }

    /// Die Spielweise bringt ihr Tempo mit. Danach lässt es sich frei ändern.
    func prefer(_ engine: OpponentChoice.Engine) {
        guard engine != opponentChoice.engine else { return }
        opponentChoice.engine = engine
        opponentPace = engine.usualPace
    }

    /// Ob der Coach jetzt fragen soll, ob die Meldungen stören. Wer den Schalter schon einmal benutzt hat, kennt ihn und wird nie gefragt.
    func asksAboutLiveCoach(after reaction: NudgeHabit.Reaction) -> Bool { !isStored("coach.live") && nudgeHabit.note(reaction) }

    /// Was das Brett während der Partie zeigt und wann es tönt.
    var boardOptions: BoardOptions {
        BoardOptions(showsLegalTargets: showsLegalTargets, blinksOpponentMove: blinksOpponentMove, playsTones: playsBoardTones)
    }

    fileprivate let defaults: UserDefaults
    fileprivate let registrar = ObservationRegistrar()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        adoptEarlierSettings()
    }

    /// Übernimmt, was frühere Fassungen unter anderen Schlüsseln abgelegt haben.
    private func adoptEarlierSettings() {
        // Aus dem letzten Gegner gilt die Stärke weiter, eine Vorliebe für Stockfish war das nicht.
        if !isStored("game.opponentChoice"), let opponent: OpponentConfig = read("game.opponent") {
            var choice = OpponentChoice(opponent)
            choice.engine = .maia
            opponentChoice = choice
        }
        // Früher gab es nur die Suche und Namen.
        if !isStored("online.way"), read("online.strangers") == true { onlineWay = .seek }
        // Früher gab es nur an und aus.
        if !isStored("coach.two"), read("coach.live.two") == true { coachForTwo = .both }
        // Den Hinweis auf die große Uhr gab es zuerst als Zeile in der Partie.
        if !isStored("app.explained"), read("app.clockHintSeen") == true { explained = [.clock] }
        if !isStored("spoken"), read("board.readAloud") == true { readAloud = .all }
    }

    private func isStored(_ key: String) -> Bool { defaults.data(forKey: key) != nil }

    fileprivate func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

/// Eine Einstellung mit Schlüssel und Vorgabe. Der Wert liegt nur in `UserDefaults`, SwiftUI erfährt von jeder Änderung.
/// `@Observable` verträgt keine Property Wrapper, deshalb meldet dieser hier selbst.
@propertyWrapper
struct Setting<Value: Codable> {
    private let key: String
    private let fallback: Value

    init(wrappedValue: Value, _ key: String) {
        self.key = key
        fallback = wrappedValue
    }

    @available(*, unavailable, message: "Nur in AppSettings verwendbar")
    var wrappedValue: Value {
        get { fallback }
        set {}
    }

    @MainActor
    static subscript(
        _enclosingInstance settings: AppSettings,
        wrapped value: ReferenceWritableKeyPath<AppSettings, Value>,
        storage setting: ReferenceWritableKeyPath<AppSettings, Setting>
    ) -> Value {
        get {
            settings.registrar.access(settings, keyPath: value)
            let setting = settings[keyPath: setting]
            return settings.read(setting.key) ?? setting.fallback
        }
        set {
            settings.registrar.withMutation(of: settings, keyPath: value) {
                settings.defaults.set(try? JSONEncoder().encode(newValue), forKey: settings[keyPath: setting].key)
            }
        }
    }
}
