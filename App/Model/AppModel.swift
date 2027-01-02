import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineAdapters
import EngineKit
import Foundation
import LichessKit
import Observation
import PlaySession
import SwiftUI
import UIKit

@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let hub: BoardHub
    let library: ModelLibrary
    /// Gewählt, aber noch nicht geladen. Bis dahin gilt das bisherige Modell weiter.
    private(set) var missingModel: MaiaModel?
    let coachAccount: CoachAccount
    let gameLibrary: GameLibrary
    let lichess: LichessAccount
    let chessCom: ChessComAccount
    let progress: PlayerProgress
    let package: ExtraPackage
    let arrival: AppArrival
    var path: [Route] = [] {
        willSet { if !path.isEmpty, newValue.last != .game, newValue.count == path.count, newValue != path { PageSlide.run() } }
    }
    private(set) var session: GameSession?
    /// Wie die offene Partie auf den Bildschirm kam, und wo das Brett dabei auf der Startseite lag.
    @ObservationIgnored private(set) var entrance = (GameEntrance(.appears, staysOnTable: false), from: CGRect?.none)
    /// Wo das Brett der Startseite gerade liegt.
    @ObservationIgnored var homeBoard: CGRect?
    /// Gesetzt, solange jemand angemeldet ist, der bei Lichess spielen darf.
    private(set) var lobby: OnlineLobby?
    var isShowingIntro: Bool { didSet { if !isShowingIntro { settings.hasSeenIntro = true } } }

    /// Gesetzt, solange sich zwei iPhones für eine Partie suchen.
    var pairing: NearbyPairing?
    /// Gesetzt, solange das Fenster „Partien vom Brett“ offen ist.
    var boardImport: BoardImport?
    /// Gesetzt, solange das Fenster mit den Partien von dort offen ist.
    var importPlatform: ChessPlatform?
    /// Fehlt, solange die App dort kein Konto kennt.
    private(set) var accountGames: AccountGames?

    private let stockfish: LazyStockfish
    private let maia: MaiaService
    private let coachOverride: (any ChessCoach & ConversationWriter)?
    private let makeNearbyLink: @MainActor (NearbyInvitation, _ isHost: Bool) -> any NearbyLink
    /// Auswertungen entstehen beim Aufbau der Bildschirme und dürfen deshalb keine Aktualisierung auslösen.
    @ObservationIgnored private lazy var reviews = ReviewDesk { [unowned self] record in
        Log.attempt("Auswertung öffnen") {
            try ReviewSession(record: record, reviewer: GameReviewer(analyzer: stockfish, predictor: maia), coach: coach, board: hub) { [gameLibrary] in
                gameLibrary.apply($0)
            }
        }
    }
    /// Ob auch ältere Partien ohne Auswertung nachgeholt werden. Nur die Demo rechnet nicht von sich aus, das bremste jeden Test.
    @ObservationIgnored var catchesUpOnReviews = true
    /// Wartet noch auf das andere iPhone. Beim Schließen des Fensters ist `pairing` schon leer.
    @ObservationIgnored private var seeking: NearbyPlay?
    @ObservationIgnored private let companion: GameCompanion
    @ObservationIgnored let sounds: SoundEffects
    @ObservationIgnored private let loginWindow = LichessLoginWindow()

    /// Ob die App zu sehen ist.
    var isInForeground = true {
        didSet {
            guard isInForeground != oldValue else { return }
            companion.isInForeground = isInForeground
            lobby?.setInBackground(!isInForeground)
            reviewAhead()
            if isInForeground { refreshNews() }
            // Beendet iOS die App im Hintergrund, wäre die Partie sonst wieder da.
            if !isInForeground { gameLibrary.emptyTrash() }
        }
    }
    /// Achtet darauf, ob der andere eine Partie an zwei Geräten wieder geöffnet hat.
    private var lookout: NearbyLookout?

    /// Karte, die gerade etwas zum ersten Mal erklärt. Wer sie geschlossen hat, sieht sie nicht wieder.
    var explainer: Explainer? { didSet { if let oldValue, explainer == nil { settings.explained.insert(oldValue) } } }

    /// Wobei jemand auf das Zusatzpaket gestoßen ist. Solange ist das Fenster dazu offen, und nur Antippen öffnet es.
    enum PackageOccasion: Equatable {
        case question(TalkQuestion), boardStyle(BoardStyle), settings
    }

    /// Nach dem Freischalten geht es dort weiter, wo das Schloss stand.
    var packageOccasion: PackageOccasion? {
        didSet {
            guard let oldValue, packageOccasion == nil, package.isUnlocked else { return }
            switch oldValue {
            case .question(let question): session?.ask(question)
            case .boardStyle(let style): settings.boardStyle = style
            case .settings: break
            }
        }
    }

    /// Das Brett, das überall zu sehen ist.
    var boardStyle: BoardStyle { settings.boardStyle.shown(isUnlocked: package.isUnlocked) }

    /// Was die Startseite nach einem Update meldet. Steht fest, bevor sie zu sehen ist, damit dort nichts nachrückt.
    private(set) var news: Release?

    /// Beim ersten Löschen steht dabei, was es bedeutet.
    private(set) var explainsDeletion = false
    @ObservationIgnored private var undoTimer: Task<Void, Never>?

    var onGameStart: (@MainActor () -> Void)?
    /// So lange lässt sich eine gelöschte Partie zurückholen. Die Demo wartet länger, damit auch langsame Tests es sehen.
    var undoLimit = Duration.seconds(6)
    /// So lange steht ein `Notice`. Auch hier wartet die Demo länger.
    var noticeLimit = Duration.seconds(3)
    /// So lange steht eine Einladung am oberen Rand, wie eine Mitteilung von iOS.
    var invitationLimit = Duration.seconds(5)
    /// Nur die Demo wartet kürzer.
    var boardSearchLimit = Duration.seconds(30)

    static func make() -> AppModel {
        #if DEBUG
        if let demo = Demo.fromLaunchArguments() { return demo.makeModel() }
        #endif
        let settings = AppSettings()
        return AppModel(settings: settings, board: ChessnutBluetoothBoard(),
                        directory: URL.applicationSupportDirectory.appending(path: "Companion"),
                        coachAccount: CoachAccount(host: Bundle.main.object(forInfoDictionaryKey: "CoachHost") as? String,
                                                   store: CoachKeychain(), http: URLSessionHTTPClient()),
                        lichessStore: LichessKeychain(), package: AppStorePackage.make(state: settings.packageState),
                        arrival: AppArrival(lastUse: settings.lastUse))
    }

    init(settings: AppSettings, board: any BoardConnection, directory: URL, coachAccount: CoachAccount, coach: (any ChessCoach & ConversationWriter)? = nil,
         lichessStore: any LichessCredentialStore, lichessHTTP: any HTTPClient & HTTPLineClient = URLSessionHTTPClient(),
         chessComHTTP: any HTTPClient = URLSessionHTTPClient(), package: ExtraPackage,
         arrival: AppArrival = AppArrival(), speech: (any SpeechOutput)? = nil, sound: (any SoundOutput)? = nil,
         nearbyLink: @escaping @MainActor (NearbyInvitation, _ isHost: Bool) -> any NearbyLink = { NearbyNetworkLink(invitation: $0, isHost: $1) }) {
        self.settings = settings
        self.arrival = arrival
        isShowingIntro = !settings.hasSeenIntro
        hub = BoardHub(connection: board)
        let narrator = Narrator(output: speech ?? SpeechService())
        sounds = SoundEffects(output: sound ?? SoundService(), narrator: narrator) { settings.playsSounds }
        companion = GameCompanion(settings: settings, hub: hub, narrator: narrator, sounds: sounds)
        hub.keptGames = settings.keptOnBoard
        hub.onKeptGames = { settings.keptOnBoard = $0 }
        let store = EngineAssetStore()
        library = ModelLibrary(store: store)
        if library.state(settings.opponentChoice.maiaModel) != .ready { settings.opponentChoice.maiaModel = .small }
        stockfish = LazyStockfish(store: store)
        maia = MaiaService { model in
            guard let url = store.url(for: EngineAssets.maia(model)) else { throw EngineError.notAvailable("Maia") }
            return try OnnxMaiaInference(modelURL: url)
        }
        gameLibrary = GameLibrary(archive: GameArchive(directory: directory.appending(path: "Games")),
                                  recordings: RecordingArchive(directory: directory.appending(path: "Recordings")))
        lichess = LichessAccount(store: lichessStore, http: lichessHTTP,
                                 uploads: UploadQueue(fileURL: directory.appending(path: "uploads.json")), library: gameLibrary)
        chessCom = ChessComAccount(name: settings.chessComName, http: chessComHTTP)
        chessCom.onChange = { settings.chessComName = $0 }
        progress = PlayerProgress(library: gameLibrary)
        self.package = package
        coachOverride = coach
        makeNearbyLink = nearbyLink
        self.coachAccount = coachAccount
        library.onReady = { [weak self] item in
            if item == self?.missingModel { self?.chooseModel(item) }
        }
        gameLibrary.onFailure = { Log.failure($0, $1) }
        gameLibrary.onChange = { [weak self] record in
            if settings.uploadsToLichess { self?.lichess.upload(record) }
            self?.updateProgress(after: record)
        }
        gameLibrary.onDelete = { [weak self] id in
            // Lief bis jetzt weiter, falls die Partie noch zurückkommt.
            self?.reviews.forget(id)
            self?.lichess.forget(id)
        }
        package.onStateChange = { settings.packageState = $0 }
        package.onAccessChange = { [weak self] in self?.session?.questionsChanged() }
        lichess.onFailure = { Log.failure($0, $1) }
        lichess.onSignOut = { [weak self] in
            self?.closeLobby()
            if self?.importPlatform == .lichess { self?.accountGames = nil }
        }
        // Ohne Einführung kommt man von einer Fassung, die sich noch nichts gemerkt hat. Sonst ist hier alles gleich neu.
        if settings.news == nil { settings.news = ReleaseNews(settled: settings.hasSeenIntro ? nil : Bundle.main.version) }
        refreshNews()
    }

    func load() async {
        await gameLibrary.load()
        Task {
            await progress.update()
            reviewAhead()
        }
        Task { await package.follow() }
        // Still und ohne Ende: Schaltet jemand sein Brett später ein, ist es einfach da.
        if settings.remembersBoard { hub.connect() }
        lichess.retryUploads()
        openLobby()
    }

    // MARK: - Neuerungen nach einem Update

    private func refreshNews() { news = Bundle.main.version.flatMap { settings.news?.release(for: $0) } }

    /// Die Zeile auf der Startseite ist gerade zu sehen. Nach drei solchen Tagen kommt sie nicht wieder.
    func sawNews() {
        guard let news, var state = settings.news else { return }
        state.saw(news)
        if state != settings.news { settings.news = state }
    }

    /// Mit dem Kreuz. Die Antwort sagt, ob dazu gehört, wo man die Neuerungen wiederfindet: nur beim ersten Mal.
    func dismissNews() -> Bool {
        let isFirst = settings.news?.knowsPlace == false
        if let version = Bundle.main.version { settings.news?.dismiss(version) }
        news = nil
        return isFirst
    }

    /// Die Seite „Neuerungen“ ist offen. Die Zeile geht erst, wenn die Startseite ganz verdeckt ist, sonst rückte dort noch im Wegfahren alles hoch.
    func openedNews() async {
        if let version = Bundle.main.version { settings.news?.settle(version) }
        try? await Task.sleep(for: .seconds(1))
        news = nil
    }

    // MARK: - Brett

    func makeBoardSearch() -> BoardSearch { BoardSearch(hub: hub, limit: boardSearchLimit) }

    /// Trennt das Brett und sucht es auch beim nächsten Start nicht mehr.
    func disconnectBoard() {
        settings.remembersBoard = false
        hub.disconnect()
    }

    /// Gespielt wird am echten Brett, das iPhone liegt daneben. Ein Abbruch der Verbindung ändert daran nichts.
    var isAtBoard: Bool {
        switch hub.state {
        case .connected, .reconnecting: true
        default: false
        }
    }

    // MARK: - Partien

    var currentGame: GameRecord? { gameLibrary.records.current }
    /// Deine Farbe, wenn sie von Partie zu Partie wechselt.
    var nextSide: Side { gameLibrary.records.nextSideAgainstComputer }
    /// Auf dem Brett stehen schon Figuren, mit denen eine neue Partie beginnen könnte.
    var offersBoardPosition: Bool { hub.state.isConnected && hub.livePlacement.map(gameLibrary.records.offersStart(from:)) ?? false }
    /// Beendete und unterbrochene Partien.
    var games: [GameRecord] { gameLibrary.records.played }

    /// `opponent`: `nil` für eine Partie zu zweit, nur dort gibt es Namen. `position`: Stellung vom Brett, sonst die Grundstellung.
    func startGame(_ opponent: OpponentConfig?, side: Side, names: PlayerNames? = nil, timeControl: TimeControl? = nil, helpLimit: Int? = nil,
                   from position: ChessGame? = nil) {
        start(position.map { GameRecord(fromBoard: $0, opponent: opponent, playerSide: side, names: names, timeControl: timeControl, helpLimit: helpLimit) }
            ?? GameRecord(opponent: opponent, playerSide: side, names: names, timeControl: timeControl, helpLimit: helpLimit))
    }

    /// Gleich losspielen, mit allem wie eingestellt.
    func startUsualGame() { startGame(settings.opponentChoice.config, side: drawSide(), timeControl: settings.timeControl) }

    /// Deine Farbe gegen den Computer, bei „Zufall“ jedes Mal neu gelost.
    func drawSide() -> Side { settings.side.fixed(next: nextSide) ?? (Bool.random() ? .white : .black) }

    /// Aus einer Stellung der Auswertung gegen den Computer.
    func continueGame(from position: ChessGame, as side: Side, against opponent: OpponentConfig) {
        start(GameRecord(continuing: position, as: side, against: opponent))
    }

    /// `nearby`: Verbindung zum zweiten iPhone, wenn sie schon steht.
    private func start(_ record: GameRecord, over nearby: NearbyPlay? = nil) {
        for record in gameLibrary.records.unplayed { delete(record.id) }
        open(record, over: nearby)
    }

    /// Von der Startseite aus bleibt es dasselbe Brett, denn dort liegt schon diese Partie.
    func resume(_ record: GameRecord) { open(record, keepsBoard: path.isEmpty && (homeBoard?.maxY ?? 0) > 200) }

    /// `opponent`: angepasste Stärke, sonst bleibt es beim Gegner von eben.
    func rematch(of record: GameRecord, against opponent: OpponentConfig? = nil) {
        if let online = record.online { return challengeAgain(online, record) }
        // Getauscht säße man in der Stellung auf der anderen Seite, das wäre eine andere Aufgabe.
        if record.startsFromPosition { return start(GameRecord(repeating: record)) }
        startGame(opponent ?? record.opponent, side: record.playerSide.opposite, names: record.names?.swapped, timeControl: record.clock?.control,
                  helpLimit: record.helpLimit)
    }

    private func open(_ record: GameRecord, over nearby: NearbyPlay? = nil, keepsBoard: Bool = false) {
        var remote: (any RemotePlay)?
        if let game = record.online {
            guard lichess.canPlay, let client = lichess.client else {
                lichess.askToResume()
                return showOnline()
            }
            remote = OnlinePlay(game: game, side: record.playerSide, client: client)
        } else if let game = record.nearby {
            guard let play = nearby ?? makeNearbyPlay(game, record) else { return }
            follow(play, in: record.id)
            remote = play
        }
        // Gegner und Live-Coach brauchen die Rechenzeit. Nachgeholt wird sie nach dieser Partie.
        reviews.pause()
        session?.pause()
        // Die Auswertung verschwindet erst nach dem Start vom Bildschirm und nähme der Partie das Brett sonst wieder weg.
        reviews.opened?.leaveBoard()
        let router = OpponentRouter(stockfish: stockfish, maia: maia)
        guard let new = Log.attempt("Partie öffnen", {
            try GameSession(record: record, opponent: router, analyzer: stockfish, writer: coach,
                            isLiveCoachOn: { [settings] record, side in
                                record.isTwoPlayer ? settings.coachForTwo.includes(side, ownSide: record.playerSide) : settings.liveCoach
                            }, asksFreely: { [settings, package] in package.isUnlocked || settings.coachAllowance.isUnlimited(in: $0) },
                            onQuestion: { [settings, package] in if !package.isUnlocked { settings.coachAllowance.count($0) } }, board: hub,
                            remote: remote, thinkTime: ThinkTime(pace: settings.opponentPace, for: settings.opponentChoice.engine),
                            onChange: { [gameLibrary] in gameLibrary.apply($0) })
        }) else { return }
        // Abgebrochen, ohne dass beide gezogen haben. Der Bildschirm der Partie bleibt offen.
        new.onAbort = { [gameLibrary] in gameLibrary.delete(record.id) }
        new.endingPlace = { [weak self] in self?.endingPlace ?? .unseen }
        // Für die Revanche bleibt der Bildschirm stehen.
        let isNewPage = path.last != .game
        if isNewPage {
            let way: GameEntrance.Way = isCalm ? .still : keepsBoard ? .stays : .appears
            entrance = (GameEntrance(way, staysOnTable: isAtBoard && settings.showsBoardIn3D), from: homeBoard)
        }
        // Vor dem Zeigen, sonst stünde kurz „Dein Zug“ da, auch wenn der Gegner beginnt.
        new.start(after: isNewPage ? entrance.0.length : .zero)
        // Wer aus der Liste oder einer Auswertung einsteigt, kommt auch dorthin zurück.
        let newPath = path.filter { $0 == .games || $0.reviewedGame != nil } + [.game]
        if isNewPage {
            PageCurtain.open {
                session = new
                path = newPath
            }
        } else {
            session = new
            path = newPath
        }
        companion.follow(new)
        onGameStart?()
    }

    /// Wer wenig Bewegung wünscht oder sich den Bildschirm vorlesen lässt, hat von einem Auftritt nichts.
    private var isCalm: Bool { UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning }

    private var endingPlace: GameEnding.Place {
        guard isInForeground else { return .unseen }
        if isAtBoard { return .board(in3D: settings.showsBoardIn3D && !isCalm) }
        return isCalm ? .still : .screen
    }

    func leaveGame() {
        companion.follow(nil)
        session?.pause()
    }

    /// Zu zweit der Name der Seite, um die es in der offenen Auswertung geht. Sonst `nil`, dann ist es der Nutzer.
    var reviewedPlayer: String? { reviews.opened.flatMap { $0.record.isTwoPlayer ? $0.record.name(of: $0.side) : nil } }

    /// Dieselbe Auswertung für alle ihre Bildschirme, bis eine andere Partie geöffnet wird.
    func review(for id: UUID) -> ReviewSession? {
        // Gerade gelöscht: Solange die Seite noch hinausgleitet, zeigt sie die Partie weiter.
        if let opened = reviews.opened, opened.record.id == id { return opened }
        return gameLibrary[id].flatMap { reviews.open($0) }
    }

    /// Eine Auswertung kennt nur den Stand, mit dem sie geöffnet wurde. Hochgeladen wird die Partie vielleicht erst danach.
    func webPage(of record: GameRecord) -> (platform: ChessPlatform, url: URL)? { record.webPage ?? gameLibrary[record.id]?.webPage }

    /// Der Nutzer ist auf einem anderen Bildschirm angekommen.
    func pathChanged() {
        if !path.contains(where: { $0.reviewedGame != nil }) { reviews.close() }
        reviewAhead()
    }

    /// Löscht auf Widerruf. Wo man danach landet, steht `deletionNotice()`.
    func trash(_ id: UUID) {
        close(id)
        explainsDeletion = !settings.hasSeenDeletion || (explainsDeletion && gameLibrary.trashed != nil)
        settings.hasSeenDeletion = true
        withAnimation(.page) { gameLibrary.trash(id) }
        AccessibilityNotification.Announcement("Partie gelöscht").post()
        // Eine Erklärung will gelesen sein, und mit VoiceOver dauert der Weg zum Knopf länger.
        let limit = undoLimit * (explainsDeletion || UIAccessibility.isVoiceOverRunning ? 3 : 1)
        undoTimer?.cancel()
        undoTimer = Task { [gameLibrary] in
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            withAnimation(.page) { gameLibrary.emptyTrash() }
        }
    }

    func restoreTrashed() {
        undoTimer?.cancel()
        withAnimation(.page) { gameLibrary.restore() }
        Task { await progress.update() }
    }

    private func delete(_ id: UUID) {
        close(id)
        gameLibrary.delete(id)
    }

    private func close(_ id: UUID) {
        if reviews.opened?.record.id == id { reviews.close() }
        if session?.id == id {
            leaveGame()
            session = nil
        }
    }

    // MARK: - Profil

    /// Dein Name, sonst der eines verbundenen Kontos.
    var playerName: String? { PlayerNames.tidy(settings.ownName) ?? ChessPlatform.allCases.lazy.compactMap(accountName).first }

    var strength: PlayerStrength? { progress.strength(stated: settings.statedStrength) }

    // MARK: - Verlauf

    private func updateProgress(after record: GameRecord) {
        guard record.isFinished else { return }
        Task {
            await progress.update()
            reviewAhead()
        }
    }

    /// Wertet Partien aus, bevor sie jemand öffnet: gleich nach ihrem Ende, danach ältere, denen die Auswertung noch fehlt.
    /// So geht ihre Seite sofort auf, und nach der Partie gibt es eine Bilanz zum Vorsatz. Das Sprachmodell wird dafür nicht gefragt.
    private func reviewAhead() {
        let device = ProcessInfo.processInfo
        // iOS beendet Apps, die im Hintergrund lange rechnen. In der Partie und in einer Auswertung braucht der Bildschirm selbst die Engine.
        guard isInForeground, !(isInGame && session?.isEnded == false), path.last?.reviewedGame == nil,
              !device.isLowPowerModeEnabled, device.thermalState == .nominal || device.thermalState == .fair else { return }
        reviews.workAhead(on: gameLibrary.records.awaitingReview.filter { catchesUpOnReviews || $0.id == session?.id })
    }

    // MARK: - Partien vom Brett

    func showImport() {
        boardImport = BoardImport(hub: hub) { [gameLibrary] in try await gameLibrary.add($1, from: $0) }
    }

    func importGames(includingOlder: Bool) {
        guard let boardImport else { return }
        Task { await boardImport.run(includingOlder: includingOlder) }
    }

    // MARK: - Partien von Schachplattformen

    func accountName(_ platform: ChessPlatform) -> String? {
        switch platform {
        case .lichess: lichess.name
        case .chessCom: chessCom.name
        }
    }

    func showGames(from platform: ChessPlatform) {
        accountGames = nil
        importPlatform = platform
    }

    /// Beim ersten Mal die neuesten Partien, danach ältere.
    func loadAccountGames() async {
        if accountGames == nil, let importPlatform, let history = history(of: importPlatform) {
            accountGames = AccountGames(history, library: gameLibrary)
        }
        guard let games = accountGames else { return }
        await games.load()
        guard games === accountGames else { return }
        switch games.problem {
        case .signedOut: lichess.reject()
        case .unknownName:
            accountGames = nil
            chessCom.reject()
        default: break
        }
    }

    private func history(of platform: ChessPlatform) -> (any GameHistory)? {
        guard let name = accountName(platform) else { return nil }
        switch platform {
        case .lichess:
            guard let client = lichess.client else { return nil }
            return LichessHistory(client: client, userName: name)
        case .chessCom: return ChessComHistory(client: chessCom.client, userName: name)
        }
    }

    // MARK: - Maia-Modelle

    /// Fehlt das gewählte Modell noch, wird es erst zum Standard, sobald es geladen ist. Ein anderer Download dafür ist dann hinfällig.
    func chooseModel(_ item: MaiaModel) {
        if let missingModel, missingModel != item { library.cancel(missingModel) }
        let isReady = library.state(item) == .ready
        missingModel = isReady ? nil : item
        if isReady { settings.opponentChoice.maiaModel = item }
    }

    /// Wer das Angebot zum Laden stehen lässt, bleibt beim bisherigen Modell.
    func dropModelOffer() {
        if let missingModel, !library.isLoading(missingModel) { self.missingModel = nil }
    }

    /// Das bevorzugte Modell ist immer geladen, sonst ließe sich keine Partie starten.
    func deleteModel(_ item: MaiaModel) {
        library.delete(item)
        if settings.opponentChoice.maiaModel == item { settings.opponentChoice.maiaModel = .small }
    }

    // MARK: - Coach

    private var coach: (any ChessCoach & ConversationWriter)? { coachOverride ?? coachAccount.coach(analyzer: stockfish) }

    // MARK: - Lichess

    func signInToLichess() {
        Task {
            await lichess.signIn(show: loginWindow.show)
            openLobby()
        }
    }

    // MARK: - Zwei iPhones

    /// Zeigt den Code, den der andere scannt.
    func inviteNearby() {
        let side = settings.invitingSide.fixed() ?? (Bool.random() ? .white : .black)
        guard let play = seekPartner(NearbyInvitation(hostSide: side, help: settings.helpAtTwoPhones, helpLimit: settings.helpLimit), isHost: true) else { return }
        pairing = NearbyPairing(play)
    }

    func scanNearby() { pairing = NearbyPairing() }

    /// Aus dem eigenen Scanner oder der Kamera-App.
    func joinNearby(_ url: URL) {
        let invitation: NearbyInvitation
        do throws(NearbyInvitation.Problem) { invitation = try NearbyInvitation(url: url) } catch {
            // Aus der Kamera-App geöffnet, soll der Grund auch zu sehen sein. Andere Adressen gehen hier niemanden etwas an.
            if pairing == nil, error == .differentVersion { scanNearby() }
            pairing?.reject(error)
            return
        }
        // Der Scanner meldet denselben Code vielleicht mehrmals, und die Kamera-App kann ihn auch später noch einmal öffnen.
        guard pairing?.play == nil, !(isInGame && session?.nearby?.invitation == invitation) else { return }
        if let known = gameLibrary.records.first(where: { $0.nearby?.invitation == invitation && !$0.isFinished }) {
            pairing = nil
            return open(known)
        }
        guard let play = seekPartner(invitation, isHost: NearbyInvitation.seeksHost(url), isJoining: true) else { return }
        if pairing == nil { pairing = NearbyPairing(play) } else { pairing?.join(play) }
    }

    func stopPairing() {
        // Hat es geklappt, gehört die Verbindung jetzt der Partie.
        if let seeking, seeking !== session?.nearby { seeking.disconnect() }
        seeking = nil
        UIApplication.shared.isIdleTimerDisabled = path.last == .game
    }

    /// Lädt mitten in einer Partie, die nur an diesem iPhone liegt, ein zweites dazu ein. `side`: wer hier bleibt.
    func share(_ session: GameSession, as side: Side) {
        session.share(as: side) { record in
            guard let game = record.nearby, let play = makeNearbyPlay(game, record) else { return nil }
            follow(play, in: record.id)
            return play
        }
    }

    private func follow(_ play: NearbyPlay, in id: UUID) {
        play.onPartner = nil
        play.onRematch = { [weak self, weak play] in
            guard let self, let play else { return }
            self.startNearbyRematch(play.nearbyGame, $0)
        }
        play.onDiscard = { [gameLibrary, settings] in
            guard let record = gameLibrary[id] else { return }
            gameLibrary.add(GameRecord(discarded: $0, of: record, ownName: settings.ownName))
        }
    }

    /// `isJoining`: Die Partie kommt vom anderen iPhone, vielleicht läuft sie schon.
    private func seekPartner(_ invitation: NearbyInvitation, isHost: Bool, isJoining: Bool = false) -> NearbyPlay? {
        guard let play = makeNearbyPlay(NearbyGame(invitation: invitation, isHost: isHost, partnerName: nil), isJoining: isJoining) else { return nil }
        play.onPartner = { [weak self, weak play] in
            guard let self, let play else { return }
            self.start(GameRecord(nearby: play.nearbyGame, startFEN: play.startFEN), over: play)
            self.pairing = nil
        }
        seeking = play
        play.connect()
        return play
    }

    /// `record`: Partie, die fortgesetzt oder geteilt wird.
    private func makeNearbyPlay(_ game: NearbyGame, _ record: GameRecord? = nil, isJoining: Bool = false) -> NearbyPlay? {
        Log.attempt("Partie an zwei iPhones") {
            // Spielten beide an diesem iPhone, hat jeder dort schon seinen Namen.
            try NearbyPlay(game, startFEN: record?.startFEN ?? ChessGame.standardFEN, moves: record?.moves ?? [], outcome: record?.outcome, isJoining: isJoining,
                           ownName: record?.names?[game.side] ?? settings.ownName, link: makeNearbyLink(game.invitation, game.isHost))
        }
    }

    private func startNearbyRematch(_ game: NearbyGame, _ invitation: NearbyInvitation) {
        start(GameRecord(nearby: NearbyGame(invitation: invitation, isHost: game.isHost, partnerName: game.partnerName)))
    }

    // MARK: - Online

    /// Hört ab jetzt auf Einladungen.
    private func openLobby() {
        guard lobby == nil, lichess.canPlay, let client = lichess.client, let name = lichess.name else { return }
        let new = OnlineLobby(client: client, userName: name) { [weak self] in self?.startOnline($0, side: $1) }
        new.onSignedOut = { [weak self] in self?.lichess.reject() }
        lobby = new
        new.open()
    }

    private func closeLobby() {
        lobby?.close()
        lobby = nil
    }

    private func startOnline(_ game: OnlineGame, side: Side) {
        // Vielleicht wurde sie hier schon begonnen und dann verlassen.
        open(gameLibrary.records.first { $0.online?.id == game.id } ?? GameRecord(online: game, playerSide: side))
    }

    private func challengeAgain(_ online: OnlineGame, _ record: GameRecord) {
        settings.onlineWay = .name
        settings.friendName = online.opponentName
        let control = record.clock?.control ?? settings.onlineTimeControl
        showOnline()
        lobby?.rematch(of: online, control, side: record.playerSide.opposite)
    }

    private func showOnline() {
        path = [.newGame(.online)]
    }

    /// Einladung, die sich gerade zeigen lässt. Sonst wartet sie.
    var invitation: BannerInvitation? {
        // Am anderen Gerät wartet jemand auf deinen Zug. Annehmen ließe sich jetzt ohnehin nichts.
        if isInRemoteGame { return nil }
        // Wer im selben Raum sitzt, geht vor.
        if let lookout, let call = lookout.call {
            return BannerInvitation(id: "\(lookout.record.id) \(call.title)", name: call.name, title: call.title, detail: call.detail, hint: "Öffnet die Partie") { [weak self] in
                guard let self, let record = self.gameLibrary[lookout.record.id] else { return }
                self.resume(record)
            } close: { lookout.markAnnounced() }
        }
        return lobby?.news.map { news in
            BannerInvitation(id: news.id, name: news.name, title: news.title, detail: news.detail, hint: "Öffnet die Einladung") { [weak self] in self?.showInvitations() }
                close: { [lobby] in lobby?.markAnnounced(news) }
        }
    }

    private var isInGame: Bool { path.last == .game }
    private var isInRemoteGame: Bool { isInGame && session.map { $0.remote != nil && !$0.isEnded } == true }

    /// Partie an zwei Geräten, bei der es sich lohnt, auf den anderen zu achten. Nur solange die App zu sehen ist und niemand hier in dieser
    /// oder einer anderen Partie gegen ein zweites Gerät sitzt.
    var awaitedGame: UUID? {
        guard isInForeground, pairing == nil, !isInRemoteGame, let record = gameLibrary.records.awaited(), !(isInGame && session?.id == record.id) else { return nil }
        return record.id
    }

    /// Nach jeder Änderung von `awaitedGame`.
    func lookOut() {
        lookout?.close()
        lookout = awaitedGame.flatMap { gameLibrary[$0] }.flatMap { record in
            record.nearby.map { NearbyLookout(record, link: makeNearbyLink($0.invitation, $0.isHost)) }
        }
        lookout?.open()
    }

    /// Dorthin, wo man die von Lichess annimmt. Eine laufende Partie bleibt auf der Startseite unter „Weiterspielen“.
    func showInvitations() {
        path = path.filter { $0 != .game } + [.newGame(.online)]
    }

    #if DEBUG
    func pairNearby(_ invitation: NearbyInvitation, isHost: Bool) { pairing = seekPartner(invitation, isHost: isHost).map { NearbyPairing($0) } }
    func seed(_ records: [GameRecord]) { for record in records.reversed() { gameLibrary.add(record) } }
    #endif
}
