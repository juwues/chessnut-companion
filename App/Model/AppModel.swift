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
    var path: [Route] = []
    private(set) var records: [GameRecord] = []
    private(set) var session: GameSession?
    private(set) var hasClaudeKey: Bool
    private(set) var isSigningIn = false
    var lichessProblem: String?
    /// Angemeldet und mit der Erlaubnis, dort zu spielen.
    private(set) var canPlayOnline = false
    /// Gesetzt, solange „Online“ in „Neue Partie“ offen ist.
    private(set) var lobby: OnlineLobby?
    /// Eine Partie ließ sich nicht speichern. Kommt erst wieder, wenn es dazwischen geklappt hat.
    var isSavingProblemShown = false
    /// So viele gespeicherte Partien lassen sich nicht lesen. Ihre Dateien bleiben liegen.
    private(set) var unreadableGames = 0
    var isShowingIntro: Bool { didSet { if !isShowingIntro { settings.hasSeenIntro = true } } }

    /// Gesetzt, solange das Fenster „Partien vom Brett“ offen ist.
    var boardImport: BoardImport?

    private let archive: GameArchive
    private let recordings: RecordingArchive
    private let uploads: UploadQueue
    private let stockfish: LazyStockfish
    private let maia: MaiaService
    private let coachOverride: (any ChessCoach)?
    private let lichessOverride: (any HTTPClient & HTTPLineClient)?
    /// Wird beim Aufbau der Bildschirme angelegt und darf deshalb keine Aktualisierung auslösen.
    @ObservationIgnored private var openReview: ReviewSession?
    @ObservationIgnored private let login = LichessLogin()
    @ObservationIgnored private var isSavingFailing = false
    @ObservationIgnored private let changes: AsyncStream<Change>.Continuation

    private enum Change: Sendable { case save(GameRecord), delete(UUID) }

    var onGameStart: (@MainActor () -> Void)?

    static func make() -> AppModel {
        #if DEBUG
        if let demo = Demo.fromLaunchArguments() { return demo.makeModel() }
        #endif
        return AppModel(settings: AppSettings(), board: ChessnutBluetoothBoard(),
                        directory: URL.applicationSupportDirectory.appending(path: "Companion"))
    }

    init(settings: AppSettings, board: any BoardConnection, directory: URL, coach: (any ChessCoach)? = nil, hasClaudeKey: Bool? = nil,
         lichess: (any HTTPClient & HTTPLineClient)? = nil) {
        self.settings = settings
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
        let archive = GameArchive(directory: directory.appending(path: "Games"))
        self.archive = archive
        let recordings = RecordingArchive(directory: directory.appending(path: "Recordings"))
        self.recordings = recordings
        let uploads = UploadQueue(fileURL: directory.appending(path: "uploads.json"))
        self.uploads = uploads
        coachOverride = coach
        lichessOverride = lichess
        self.hasClaudeKey = hasClaudeKey ?? (Keychain.string(for: .claudeAPIKey) != nil)
        canPlayOnline = lichess != nil || (settings.lichessName != nil && Self.lichessToken?.canPlay == true)
        // Ein Strom statt einzelner Tasks, damit ältere Stände nie neuere überschreiben und Gelöschtes gelöscht bleibt.
        let (stream, continuation) = AsyncStream.makeStream(of: Change.self)
        changes = continuation
        Task { [weak self] in
            for await change in stream {
                switch change {
                case .save(let record):
                    do {
                        try await archive.save(record)
                        self?.isSavingFailing = false
                    } catch { self?.savingFailed(error) }
                case .delete(let id):
                    do { try await archive.delete(id) } catch { Log.failure("Partie löschen", error) }
                    do { try await uploads.remove(gameID: id) } catch { Log.failure("Vormerkung löschen", error) }
                    await recordings.forget(game: id)
                }
            }
        }
    }

    func load() async {
        let stored = await archive.load()
        let known = Set(records.map(\.id))
        records += stored.games.filter { !known.contains($0.id) }
        unreadableGames = stored.unreadable.count
        for (file, error) in stored.unreadable { Log.failure("Partie \(file.lastPathComponent) lesen", error) }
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

    func applyBoardOptions() {
        hub.showsLegalTargets = settings.showsLegalTargets
        hub.blinksOpponentMove = settings.blinksOpponentMove
        hub.playsTones = settings.playsBoardTones
    }

    // MARK: - Partien

    var currentGame: GameRecord? { records.current }
    /// Beendete und unterbrochene Partien.
    var games: [GameRecord] { records.played }

    /// `opponent`: `nil` für eine Partie zu zweit.
    func startGame(_ opponent: OpponentConfig?, side: Side, timeControl: TimeControl? = nil) {
        // Wer alle Züge zurückgenommen hat, hat nichts, was man fortsetzen könnte.
        for record in records where !record.isFinished && !record.isInterrupted { delete(record.id) }
        open(GameRecord(opponent: opponent, playerSide: side, timeControl: timeControl))
    }

    func resume(_ record: GameRecord) { open(record) }

    func rematch(of record: GameRecord) {
        if let online = record.online { return challengeAgain(online, record) }
        startGame(record.opponent, side: record.playerSide.opposite, timeControl: record.clock?.control)
    }

    private func open(_ record: GameRecord) {
        var online: OnlinePlay?
        if let game = record.online {
            guard let client = lichessClient else {
                lichessProblem = "Melde dich bei Lichess an, um weiterzuspielen."
                return showOnline()
            }
            online = OnlinePlay(game: game, side: record.playerSide, client: client)
        }
        session?.pause()
        let router = OpponentRouter(stockfish: stockfish, maia: maia)
        guard let new = Log.attempt("Partie öffnen", {
            try GameSession(record: record, opponent: router, analyzer: stockfish, coach: coach,
                            isLiveCoachOn: { [settings] in $0 ? settings.liveCoachForTwo : settings.liveCoach }, board: hub,
                            online: online, thinkTime: ThinkTime(pace: settings.opponentPace),
                            onChange: { [weak self] in self?.save($0) })
        }) else { return }
        new.onAbort = { [weak self] in self?.forget(record.id) }
        session = new
        // Wer aus der Liste einsteigt, kommt auch dorthin zurück.
        path = path.contains(.games) ? [.games, .game] : [.game]
        new.start()
        onGameStart?()
    }

    func leaveGame() { session?.pause() }

    /// Dieselbe Auswertung für alle ihre Bildschirme, bis eine andere Partie geöffnet wird.
    func review(for id: UUID) -> ReviewSession? {
        if let openReview, openReview.record.id == id { return openReview }
        guard let record = records.first(where: { $0.id == id }) else { return nil }
        openReview?.cancel()
        openReview = Log.attempt("Auswertung öffnen") {
            try ReviewSession(record: record, reviewer: GameReviewer(analyzer: stockfish, predictor: maia), coach: coach) { [weak self] in
                self?.save($0)
            }
        }
        openReview?.tour.highlightsOnly = settings.highlightsOnly
        return openReview
    }

    func closeReview() {
        openReview?.cancel()
        openReview = nil
    }

    func delete(_ id: UUID) {
        // Sonst legte eine noch laufende Auswertung die Partie wieder an.
        if openReview?.record.id == id { closeReview() }
        if session?.id == id {
            session?.pause()
            session = nil
        }
        records.removeAll { $0.id == id }
        changes.yield(.delete(id))
    }

    /// Abgebrochen, ohne dass beide gezogen haben. Der Bildschirm der Partie bleibt offen.
    private func forget(_ id: UUID) {
        records.removeAll { $0.id == id }
        changes.yield(.delete(id))
    }

    private func save(_ record: GameRecord) {
        var merged = record
        let index = records.firstIndex { $0.id == record.id }
        if let index {
            // Upload und Auswertung schreiben unabhängig voneinander.
            merged.lichessURL = record.lichessURL ?? records[index].lichessURL
            merged.review = record.review ?? records[index].review
            merged.report = record.report ?? records[index].report
            merged.opponentReport = record.opponentReport ?? records[index].opponentReport
            records[index] = merged
        } else {
            records.insert(merged, at: 0)
        }
        changes.yield(.save(merged))
        if merged.outcome != nil, merged.lichessURL == nil, settings.lichessName != nil, settings.uploadsToLichess { upload(merged) }
    }

    private func savingFailed(_ error: any Error) {
        Log.failure("Partie speichern", error)
        // Sonst stünde die Meldung nach jedem Zug wieder da.
        if !isSavingFailing { isSavingProblemShown = true }
        isSavingFailing = true
    }

    // MARK: - Partien vom Brett

    func showImport() {
        boardImport = BoardImport(hub: hub) { [weak self, archive, recordings] recording, games in
            if await recordings.contains(recording) { return false }
            for game in games { try await archive.save(game) }
            // Zuletzt, damit ein Abbruch eher eine Partie doppelt lädt als eine verliert.
            try await recordings.save(recording, games: games.map(\.id), importedAt: Date())
            games.forEach { self?.save($0) }
            return true
        }
    }

    func importGames(includingOlder: Bool) {
        guard let boardImport else { return }
        Task { await boardImport.run(includingOlder: includingOlder) }
    }

    // MARK: - Maia-Modelle

    /// Das bevorzugte Modell ist immer geladen, sonst ließe sich keine Partie starten.
    func deleteModel(_ item: MaiaModel) {
        library.delete(item)
        if settings.opponentChoice.maiaModel == item { settings.opponentChoice.maiaModel = .small }
    }

    // MARK: - Coach

    /// `nil` ohne Schlüssel. Tipps, Live-Coach und Auswertung gibt es dann trotzdem, mit Texten aus `LocalCoach`.
    private var coach: (any ChessCoach)? {
        if let coachOverride { return coachOverride }
        guard hasClaudeKey else { return nil }
        return ClaudeCoach(apiKey: { Keychain.string(for: .claudeAPIKey) },
                           http: URLSessionHTTPClient(), analyzer: stockfish)
    }

    /// Leerer Text entfernt den Schlüssel.
    func setClaudeKey(_ key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if key.isEmpty { try Keychain.delete(.claudeAPIKey) } else { try Keychain.write(key, for: .claudeAPIKey) }
            hasClaudeKey = !key.isEmpty
            return true
        } catch {
            return false
        }
    }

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

    func upload(_ record: GameRecord) {
        guard let name = settings.lichessName, let pgn = Log.attempt("PGN schreiben", { try record.pgn(playerName: name) }) else { return }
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
            case .success(let imported):
                if let index = records.firstIndex(where: { $0.id == upload.gameID }) {
                    records[index].lichessURL = imported.url
                    changes.yield(.save(records[index]))
                }
            // Inzwischen kann jemand anderes angemeldet sein.
            case .failure(.unauthorized): if settings.lichessName == name { lichessRejected() }
            case .failure: break
            }
        }
    }

    // MARK: - Online

    private var lichessClient: LichessClient? {
        if let lichessOverride { return LichessClient(token: "demo", http: lichessOverride, streaming: lichessOverride) }
        guard canPlayOnline, let token = Self.lichessToken else { return nil }
        let http = URLSessionHTTPClient()
        return LichessClient(token: token.accessToken, http: http, streaming: http)
    }

    /// Zuletzt herausgeforderte zuerst.
    var onlineFriends: [String] {
        var seen: Set<String> = []
        return records.played.compactMap(\.online).filter { $0.isFriend && !$0.isGuest && seen.insert($0.opponentName).inserted }.map(\.opponentName)
    }

    func openLobby() {
        guard lobby == nil, let client = lichessClient, let name = settings.lichessName else { return }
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
        open(records.first { $0.online?.id == game.id } ?? GameRecord(online: game, playerSide: side))
    }

    private func challengeAgain(_ online: OnlineGame, _ record: GameRecord) {
        settings.playsStrangers = false
        settings.friendName = online.opponentName
        let control = record.clock?.control ?? settings.onlineTimeControl
        showOnline()
        openLobby()
        lobby?.challenge(online.opponentName, control, isRated: online.isRated, side: record.playerSide.opposite)
    }

    private func showOnline() {
        settings.playsTwoPlayer = true
        settings.playsOnline = true
        path = [.newGame]
    }

    #if DEBUG
    func seed(_ records: [GameRecord]) { for record in records.reversed() { save(record) } }
    #endif
}
