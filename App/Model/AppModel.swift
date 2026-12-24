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
    var isShowingIntro: Bool

    private let archive: GameArchive
    private let uploads: UploadQueue
    private let stockfish: LazyStockfish
    private let maia: MaiaService
    private let coachOverride: (any ChessCoach)?
    /// Wird beim Aufbau der Bildschirme angelegt und darf deshalb keine Aktualisierung auslösen.
    @ObservationIgnored private var openReview: ReviewSession?
    @ObservationIgnored private let login = LichessLogin()
    @ObservationIgnored private let saves: AsyncStream<GameRecord>.Continuation

    var onGameStart: (@MainActor () -> Void)?

    static func make() -> AppModel {
        #if DEBUG
        if let demo = Demo.fromLaunchArguments() { return demo.makeModel() }
        #endif
        return AppModel(settings: AppSettings(), board: ChessnutBluetoothBoard(),
                        directory: URL.applicationSupportDirectory.appending(path: "Companion"))
    }

    init(settings: AppSettings, board: any BoardConnection, directory: URL, coach: (any ChessCoach)? = nil) {
        self.settings = settings
        isShowingIntro = !settings.hasSeenIntro
        hub = BoardHub(connection: board)
        let store = EngineAssetStore()
        library = ModelLibrary(store: store)
        stockfish = LazyStockfish(store: store)
        maia = MaiaService { model in
            guard let url = store.url(for: EngineAssets.maia(model)) else { throw EngineError.notAvailable("Maia") }
            return try OnnxMaiaInference(modelURL: url)
        }
        let archive = GameArchive(directory: directory.appending(path: "Games"))
        self.archive = archive
        uploads = UploadQueue(fileURL: directory.appending(path: "uploads.json"))
        coachOverride = coach
        hasClaudeKey = Keychain.string(for: .claudeAPIKey) != nil
        // Ein Strom statt einzelner Tasks, damit ältere Stände nie neuere überschreiben.
        let (stream, continuation) = AsyncStream.makeStream(of: GameRecord.self)
        saves = continuation
        Task { for await record in stream { try? await archive.save(record) } }
    }

    func load() async {
        let stored = await archive.all()
        let known = Set(records.map(\.id))
        records = (records + stored.filter { !known.contains($0.id) }).sorted { $0.startedAt > $1.startedAt }
        applyBoardOptions()
        if settings.remembersBoard { hub.connect() }
        syncUploads()
    }

    func applyBoardOptions() {
        hub.showsLegalTargets = settings.showsLegalTargets
        hub.blinksOpponentMove = settings.blinksOpponentMove
        hub.playsTones = settings.playsBoardTones
    }

    func finishIntro(startingGame: Bool) {
        settings.hasSeenIntro = true
        isShowingIntro = false
        path = startingGame ? [.newGame] : []
    }

    // MARK: - Partien

    var currentGame: GameRecord? { records.first { !$0.isFinished && !$0.moves.isEmpty } }
    var finishedGames: [GameRecord] { records.filter(\.isFinished) }

    func startGame(_ opponent: OpponentConfig, side: Side) {
        // Es gibt immer nur eine laufende Partie; eine angefangene wird durch die neue ersetzt.
        for record in records where !record.isFinished { delete(record.id) }
        open(GameRecord(opponent: opponent, playerSide: side))
    }

    func resumeGame() {
        if let currentGame { open(currentGame) }
    }

    func rematch(of record: GameRecord) { startGame(record.opponent, side: record.playerSide.opposite) }

    private func open(_ record: GameRecord) {
        session?.pause()
        let router = OpponentRouter(stockfish: stockfish, maia: maia)
        guard let new = try? GameSession(record: record, opponent: router, analyzer: stockfish, coach: coach,
                                         isLiveCoachOn: { [settings] in settings.liveCoach }, board: hub,
                                         thinkTime: ThinkTime(pace: settings.opponentPace),
                                         onChange: { [weak self] in self?.save($0) }) else { return }
        session = new
        path = [.game]
        new.start()
        onGameStart?()
    }

    func leaveGame() { session?.pause() }

    /// Dieselbe Auswertung für alle ihre Bildschirme, bis eine andere Partie geöffnet wird.
    func review(for id: UUID) -> ReviewSession? {
        if let openReview, openReview.record.id == id { return openReview }
        guard let record = records.first(where: { $0.id == id }) else { return nil }
        openReview?.cancel()
        openReview = try? ReviewSession(record: record, reviewer: GameReviewer(analyzer: stockfish, predictor: maia), coach: coach) { [weak self] in
            self?.save($0)
        }
        openReview?.tour.highlightsOnly = settings.highlightsOnly
        return openReview
    }

    func closeReview() {
        openReview?.cancel()
        openReview = nil
    }

    func delete(_ id: UUID) {
        records.removeAll { $0.id == id }
        Task { try? await archive.delete(id) }
    }

    private func save(_ record: GameRecord) {
        var merged = record
        let index = records.firstIndex { $0.id == record.id }
        if let index {
            // Upload und Auswertung schreiben unabhängig voneinander.
            merged.lichessURL = record.lichessURL ?? records[index].lichessURL
            merged.review = record.review ?? records[index].review
            merged.report = record.report ?? records[index].report
            records[index] = merged
        } else {
            records.insert(merged, at: 0)
        }
        saves.yield(merged)
        if merged.isFinished, merged.lichessURL == nil, settings.lichessName != nil, settings.uploadsToLichess { upload(merged) }
    }

    // MARK: - Coach

    /// `nil` ohne Schlüssel. Tipps, Live-Coach und Auswertung gibt es dann trotzdem, mit Texten aus `LocalCoach`.
    private var coach: (any ChessCoach)? {
        if let coachOverride { return coachOverride }
        guard hasClaudeKey else { return nil }
        return ClaudeCoach(apiKey: { Keychain.string(for: .claudeAPIKey) },
                           model: { AppSettings.claudeModel(in: .standard) },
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

    private var lichessToken: LichessToken? {
        Keychain.data(for: .lichessToken).flatMap { try? JSONDecoder().decode(LichessToken.self, from: $0) }
    }

    func signInToLichess() {
        guard !isSigningIn else { return }
        isSigningIn = true
        lichessProblem = nil
        Task {
            defer { isSigningIn = false }
            do {
                let token = try await login.signIn()
                let account = try await LichessClient(token: token.accessToken).account()
                try Keychain.write(JSONEncoder().encode(token), for: .lichessToken)
                settings.lichessName = account.username
            } catch LichessError.cancelled {
            } catch {
                lichessProblem = "Anmeldung hat nicht geklappt. Versuch es noch einmal."
            }
        }
    }

    func signOutOfLichess() {
        let token = lichessToken
        try? Keychain.delete(.lichessToken)
        settings.lichessName = nil
        if let token { Task { try? await LichessOAuth().revoke(token) } }
    }

    func upload(_ record: GameRecord) {
        guard let name = settings.lichessName, let pgn = try? record.pgn(playerName: name) else { return }
        Task {
            _ = try? await uploads.enqueue(gameID: record.id, pgn: pgn)
            await processUploads()
        }
    }

    func syncUploads() { Task { await processUploads() } }

    private func processUploads() async {
        guard let token = lichessToken else { return }
        for upload in await uploads.process(using: LichessClient(token: token.accessToken)) {
            switch upload.result {
            case .success(let imported):
                if let index = records.firstIndex(where: { $0.id == upload.gameID }) {
                    records[index].lichessURL = imported.url
                    saves.yield(records[index])
                }
            case .failure(.unauthorized):
                signOutOfLichess()
                lichessProblem = "Lichess hat die Anmeldung beendet. Melde dich neu an."
            case .failure: break
            }
        }
    }

    #if DEBUG
    func seed(_ records: [GameRecord]) { for record in records.reversed() { save(record) } }
    #endif
}
