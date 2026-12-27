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

@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let hub: BoardHub
    let library: ModelLibrary
    let coachAccount: CoachAccount
    let gameLibrary: GameLibrary
    let progress: PlayerProgress
    let narrator: Narrator
    var path: [Route] = []
    private(set) var session: GameSession?
    private(set) var isSigningIn = false
    var lichessProblem: String?
    /// Angemeldet und mit der Erlaubnis, dort zu spielen.
    private(set) var canPlayOnline = false
    /// Gesetzt, solange „Online“ offen ist.
    private(set) var lobby: OnlineLobby?
    var isShowingIntro: Bool { didSet { if !isShowingIntro { settings.hasSeenIntro = true } } }

    /// Gesetzt, solange das Fenster „Partien vom Brett“ offen ist.
    var boardImport: BoardImport?
    var isShowingLichessGames = false
    /// Fehlt, solange niemand bei Lichess angemeldet ist.
    private(set) var lichessGames: LichessGames?

    private let uploads: UploadQueue
    private let stockfish: LazyStockfish
    private let maia: MaiaService
    private let coachOverride: (any ChessCoach)?
    private let lichessOverride: (any HTTPClient & HTTPLineClient)?
    /// Wird beim Aufbau der Bildschirme angelegt und darf deshalb keine Aktualisierung auslösen.
    @ObservationIgnored private var openReview: ReviewSession?
    /// Läuft ohne eigenen Bildschirm. Wer dieselbe Partie öffnet, übernimmt sie mitten im Rechnen.
    @ObservationIgnored private var backgroundReview: ReviewSession?
    @ObservationIgnored private let login = LichessLogin()

    var onGameStart: (@MainActor () -> Void)?

    static func make() -> AppModel {
        #if DEBUG
        if let demo = Demo.fromLaunchArguments() { return demo.makeModel() }
        #endif
        return AppModel(settings: AppSettings(), board: ChessnutBluetoothBoard(),
                        directory: URL.applicationSupportDirectory.appending(path: "Companion"),
                        coachAccount: CoachAccount(host: Bundle.main.object(forInfoDictionaryKey: "CoachHost") as? String,
                                                   store: CoachKeychain(), http: URLSessionHTTPClient()))
    }

    init(settings: AppSettings, board: any BoardConnection, directory: URL, coachAccount: CoachAccount, coach: (any ChessCoach)? = nil,
         lichess: (any HTTPClient & HTTPLineClient)? = nil, speech: (any SpeechOutput)? = nil) {
        self.settings = settings
        narrator = Narrator(output: speech ?? SpeechService())
        isShowingIntro = !settings.hasSeenIntro
        hub = BoardHub(connection: board)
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
        progress = PlayerProgress(library: gameLibrary)
        uploads = UploadQueue(fileURL: directory.appending(path: "uploads.json"))
        coachOverride = coach
        lichessOverride = lichess
        self.coachAccount = coachAccount
        canPlayOnline = lichess != nil || (settings.lichessName != nil && Self.lichessToken?.canPlay == true)
        gameLibrary.onFailure = { Log.failure($0, $1) }
        gameLibrary.onChange = { [weak self] record in
            self?.uploadIfFinished(record)
            self?.updateProgress(after: record)
        }
    }

    func load() async {
        await gameLibrary.load()
        Task { await progress.update() }
        applyBoardOptions()
        if settings.remembersBoard { hub.connect() }
        syncUploads()
    }

    // MARK: - Brett

    /// Verbindet von jetzt an auch bei jedem Start der App.
    func connectBoard() {
        settings.remembersBoard = true
        hub.connect()
    }

    /// Trennt das Brett oder beendet die Suche danach.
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

    var isReadingAloud: Bool { settings.readsAloud && isAtBoard }

    func applyBoardOptions() {
        hub.showsLegalTargets = settings.showsLegalTargets
        hub.blinksOpponentMove = settings.blinksOpponentMove
        hub.playsTones = settings.playsBoardTones
    }

    // MARK: - Partien

    var currentGame: GameRecord? { gameLibrary.records.current }
    /// Deine Farbe, wenn sie von Partie zu Partie wechselt.
    var nextSide: Side { gameLibrary.records.nextSideAgainstComputer }
    /// Beendete und unterbrochene Partien.
    var games: [GameRecord] { gameLibrary.records.played }

    /// `opponent`: `nil` für eine Partie zu zweit, nur dort gibt es Namen.
    func startGame(_ opponent: OpponentConfig?, side: Side, names: PlayerNames? = nil, timeControl: TimeControl? = nil) {
        start(GameRecord(opponent: opponent, playerSide: side, names: names, timeControl: timeControl))
    }

    /// Aus einer Stellung der Auswertung gegen den Computer.
    func continueGame(from position: ChessGame, as side: Side, against opponent: OpponentConfig) {
        start(GameRecord(continuing: position, as: side, against: opponent))
    }

    private func start(_ record: GameRecord) {
        for record in gameLibrary.records.unplayed { delete(record.id) }
        open(record)
    }

    func resume(_ record: GameRecord) { open(record) }

    /// `opponent`: angepasste Stärke, sonst bleibt es beim Gegner von eben.
    func rematch(of record: GameRecord, against opponent: OpponentConfig? = nil) {
        if let online = record.online { return challengeAgain(online, record) }
        // Getauscht säße man in der Stellung auf der anderen Seite, das wäre eine andere Aufgabe.
        if record.continuedFrom != nil {
            return start(GameRecord(opponent: record.opponent, playerSide: record.playerSide, startFEN: record.startFEN, timeControl: record.clock?.control))
        }
        startGame(opponent ?? record.opponent, side: record.playerSide.opposite, names: record.names?.swapped, timeControl: record.clock?.control)
    }

    private func open(_ record: GameRecord) {
        var online: OnlinePlay?
        if let game = record.online {
            guard canPlayOnline, let client = lichessClient else {
                lichessProblem = "Melde dich bei Lichess an, um weiterzuspielen."
                return showOnline()
            }
            online = OnlinePlay(game: game, side: record.playerSide, client: client)
        }
        // Gegner und Live-Coach brauchen die Rechenzeit. Nachgeholt wird sie nach dieser Partie.
        stopBackgroundReview()
        session?.pause()
        let router = OpponentRouter(stockfish: stockfish, maia: maia)
        guard let new = Log.attempt("Partie öffnen", {
            try GameSession(record: record, opponent: router, analyzer: stockfish, coach: coach,
                            isLiveCoachOn: { [settings] record, side in
                                record.isTwoPlayer ? settings.coachForTwo.includes(side, ownSide: record.playerSide) : settings.liveCoach
                            }, board: hub,
                            online: online, thinkTime: ThinkTime(pace: settings.opponentPace),
                            onChange: { [gameLibrary] in gameLibrary.apply($0) })
        }) else { return }
        // Abgebrochen, ohne dass beide gezogen haben. Der Bildschirm der Partie bleibt offen.
        new.onAbort = { [gameLibrary] in gameLibrary.delete(record.id) }
        session = new
        // Wer aus der Liste oder einer Auswertung einsteigt, kommt auch dorthin zurück.
        path = path.filter { $0 == .games || $0.reviewedGame != nil } + [.game]
        new.start()
        onGameStart?()
    }

    func leaveGame() { session?.pause() }

    /// Dieselbe Auswertung für alle ihre Bildschirme, bis eine andere Partie geöffnet wird.
    func review(for id: UUID) -> ReviewSession? {
        if let openReview, openReview.record.id == id { return openReview }
        guard let record = gameLibrary[id] else { return nil }
        openReview?.cancel()
        if backgroundReview?.record.id == id {
            openReview = backgroundReview
            backgroundReview = nil
        } else {
            stopBackgroundReview()
            openReview = makeReview(of: record)
        }
        openReview?.tour.highlightsOnly = settings.highlightsOnly
        return openReview
    }

    private func makeReview(of record: GameRecord) -> ReviewSession? {
        Log.attempt("Auswertung öffnen") {
            try ReviewSession(record: record, reviewer: GameReviewer(analyzer: stockfish, predictor: maia), coach: coach, board: hub) { [gameLibrary] in
                gameLibrary.apply($0)
            }
        }
    }

    func closeReview() {
        openReview?.cancel()
        openReview = nil
    }

    func delete(_ id: UUID) {
        if backgroundReview?.record.id == id { stopBackgroundReview() }
        if openReview?.record.id == id { closeReview() }
        if session?.id == id {
            session?.pause()
            session = nil
        }
        gameLibrary.delete(id)
        Task {
            do { try await uploads.remove(gameID: id) } catch { Log.failure("Vormerkung löschen", error) }
        }
    }

    // MARK: - Verlauf

    private func updateProgress(after record: GameRecord) {
        guard record.isFinished else { return }
        Task {
            await progress.update()
            // Nur im Anschluss an eine Partie, nicht wenn alte geladen oder geöffnet werden.
            if [session?.id, backgroundReview?.record.id].contains(record.id) { reviewInBackground() }
        }
    }

    /// Erst mit der Auswertung gibt es eine Bilanz zum Vorsatz. Das Sprachmodell wird dafür nicht gefragt.
    private func reviewInBackground() {
        let device = ProcessInfo.processInfo
        guard session?.isEnded != false, openReview == nil, !device.isLowPowerModeEnabled,
              device.thermalState == .nominal || device.thermalState == .fair, let record = progress.awaitingReview else { return }
        if backgroundReview?.record.id == record.id { return }
        backgroundReview = makeReview(of: record)
        backgroundReview?.startReview()
    }

    private func stopBackgroundReview() {
        backgroundReview?.cancel()
        backgroundReview = nil
    }

    // MARK: - Partien vom Brett

    func showImport() {
        boardImport = BoardImport(hub: hub) { [gameLibrary] in try await gameLibrary.add($1, from: $0) }
    }

    func importGames(includingOlder: Bool) {
        guard let boardImport else { return }
        Task { await boardImport.run(includingOlder: includingOlder) }
    }

    // MARK: - Partien von Lichess

    func showLichessGames() {
        lichessGames = nil
        isShowingLichessGames = true
    }

    /// Beim ersten Mal die neuesten Partien, danach ältere.
    func loadLichessGames() async {
        if lichessGames == nil, let client = lichessClient, let name = settings.lichessName {
            lichessGames = LichessGames(client: client, userName: name, library: gameLibrary)
        }
        guard let games = lichessGames else { return }
        await games.load()
        guard games.problem == .signedOut, games === lichessGames else { return }
        lichessGames = nil
        lichessRejected()
    }

    // MARK: - Maia-Modelle

    /// Das bevorzugte Modell ist immer geladen, sonst ließe sich keine Partie starten.
    func deleteModel(_ item: MaiaModel) {
        library.delete(item)
        if settings.opponentChoice.maiaModel == item { settings.opponentChoice.maiaModel = .small }
    }

    // MARK: - Coach

    private var coach: (any ChessCoach)? { coachOverride ?? coachAccount.coach(analyzer: stockfish) }

    // MARK: - Lichess

    private static var lichessToken: LichessToken? {
        Keychain.data(for: .lichessToken).flatMap { try? JSONDecoder().decode(LichessToken.self, from: $0) }
    }

    func signInToLichess() {
        guard !isSigningIn else { return }
        isSigningIn = true
        lichessProblem = nil
        Task {
            defer { isSigningIn = false }
            do {
                let earlier = Self.lichessToken
                let token = try await login.signIn()
                let account = try await LichessClient(token: token.accessToken).account()
                try Keychain.write(JSONEncoder().encode(token), for: .lichessToken)
                settings.lichessName = account.username
                canPlayOnline = token.canPlay
                // Wer nur neu zugestimmt hat, braucht die alte Anmeldung nicht mehr.
                if let earlier { Task { try? await LichessOAuth().revoke(earlier) } }
            } catch LichessError.cancelled {
            } catch {
                Log.failure("Bei Lichess anmelden", error)
                lichessProblem = "Anmeldung hat nicht geklappt. Versuch es noch einmal."
            }
        }
    }

    func signOutOfLichess() {
        let token = Self.lichessToken
        Log.attempt("Lichess-Anmeldung löschen") { try Keychain.delete(.lichessToken) }
        settings.lichessName = nil
        canPlayOnline = false
        closeLobby()
        if let token { Task { try? await LichessOAuth().revoke(token) } }
    }

    /// Lichess erkennt die Anmeldung nicht mehr an.
    func lichessRejected() {
        signOutOfLichess()
        lichessProblem = "Lichess hat die Anmeldung beendet. Melde dich neu an."
    }

    private func uploadIfFinished(_ record: GameRecord) {
        guard record.outcome != nil, record.lichessURL == nil, settings.uploadsToLichess, let name = settings.lichessName,
              let pgn = Log.attempt("PGN schreiben", { try record.pgn(playerName: name) }) else { return }
        Task {
            do { try await uploads.enqueue(gameID: record.id, pgn: pgn, account: name) } catch { Log.failure("Partie für Lichess vormerken", error) }
            await processUploads()
        }
    }

    func syncUploads() { Task { await processUploads() } }

    private func processUploads() async {
        guard let token = Self.lichessToken, let name = settings.lichessName else { return }
        for upload in await uploads.process(using: LichessClient(token: token.accessToken), account: name) {
            if case .failure(let error) = upload.result { Log.failure("Partie bei Lichess ablegen", error) }
            switch upload.result {
            case .success(let imported): gameLibrary.update(upload.gameID) { $0.lichessURL = imported.url }
            // Inzwischen kann jemand anderes angemeldet sein.
            case .failure(.unauthorized): if settings.lichessName == name { lichessRejected() }
            case .failure: break
            }
        }
    }

    // MARK: - Online

    /// Zum Spielen braucht die Anmeldung zusätzlich `canPlayOnline`.
    private var lichessClient: LichessClient? {
        if let lichessOverride { return LichessClient(token: "demo", http: lichessOverride, streaming: lichessOverride) }
        guard let token = Self.lichessToken else { return nil }
        let http = URLSessionHTTPClient()
        return LichessClient(token: token.accessToken, http: http, streaming: http)
    }

    func openLobby() {
        guard lobby == nil, canPlayOnline, let client = lichessClient, let name = settings.lichessName else { return }
        let new = OnlineLobby(client: client, userName: name) { [weak self] in self?.startOnline($0, side: $1) }
        lobby = new
        new.open()
    }

    func closeLobby() {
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
        openLobby()
        lobby?.challenge(online.opponentName, control, isRated: online.isRated, side: record.playerSide.opposite)
    }

    private func showOnline() {
        path = [.newGame(.online)]
    }

    #if DEBUG
    func seed(_ records: [GameRecord]) { for record in records.reversed() { gameLibrary.add(record) } }
    #endif
}
