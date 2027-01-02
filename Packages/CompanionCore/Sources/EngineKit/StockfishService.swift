import ChessDomain

/// Eine Stockfish-Instanz für Gegner und Analyse. Suchen laufen streng nacheinander (FIFO).
public actor StockfishService: MoveProvider, PositionAnalyzer {
    private let transport: any UCITransport
    private let threads: Int
    private let hashMB: Int
    private let thinkTime: @Sendable (Int?) -> Int
    private let handshakeTimeout: Duration
    private let searchGrace: Duration

    private var pump: Task<Void, Never>?
    private var started = false
    private var sentOptions: [String: String] = [:]

    private var busy = false
    private var queue: [(id: Int, continuation: CheckedContinuation<Void, any Error>)] = []
    private var lastID = 0

    private var inbox: [UCIMessage] = []
    private var reader: (id: Int, continuation: CheckedContinuation<UCIMessage, any Error>, timer: Task<Void, Never>)?

    /// ID der Suche, zu der `go` gesendet, aber noch kein `bestmove` gelesen wurde.
    private var activeSearch: Int?
    private var stopSent = false
    private var watchdog: Task<Void, Never>?

    public init(
        transport: any UCITransport,
        threads: Int = 2,
        hashMB: Int = 64,
        thinkTime: @escaping @Sendable (Int?) -> Int = StockfishService.defaultThinkTime,
        handshakeTimeout: Duration = .seconds(30),
        searchGrace: Duration = .seconds(10)
    ) {
        self.transport = transport
        self.threads = threads
        self.hashMB = hashMB
        self.thinkTime = thinkTime
        self.handshakeTimeout = handshakeTimeout
        self.searchGrace = searchGrace
    }

    deinit { pump?.cancel() }

    /// 600 ms bei Elo 1320 bis 1500 ms bei voller Stärke.
    public static let defaultThinkTime: @Sendable (Int?) -> Int = { elo in
        guard let elo else { return 1500 }
        return 600 + (min(max(elo, 1320), 3190) - 1320) * 900 / (3190 - 1320)
    }

    public func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        guard case .stockfish(let elo) = opponent else { throw EngineError.notAvailable("Kein Stockfish-Gegner") }
        let game = try position.game()
        guard !game.legalMoves.isEmpty else { throw EngineError.noLegalMove }
        var options = ["MultiPV": "1", "UCI_LimitStrength": "false"]
        if let elo, elo <= 3190 {
            options["UCI_LimitStrength"] = "true"
            options["UCI_Elo"] = String(max(elo, 1320))
        }
        let time = thinkTime(elo)
        let result = try await search(game, options: options, go: "go movetime \(time)",
                                      timeout: .milliseconds(time) + searchGrace)
        guard let move = result.best else { throw EngineError.noLegalMove }
        guard game.isLegal(move) else { throw EngineError.failed("Illegaler Engine-Zug \(move.uci)") }
        return move
    }

    public func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let game = try position.game()
        switch game.outcome {
        case .win(_, .checkmate): return PositionEvaluation(lines: [EngineLine(score: .mate(0), pv: [], depth: 0)])
        case .draw(.stalemate): return PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: [], depth: 0)])
        default: break
        }
        let count = max(multiPV, 1)
        var go = "go"
        if let depth = limit.depth { go += " depth \(depth)" }
        if let time = limit.moveTimeMilliseconds { go += " movetime \(time)" }
        if let nodes = limit.nodes { go += " nodes \(nodes)" }
        // Ohne Grenze liefe die Suche endlos.
        if go == "go" { go = "go depth 16" }
        let timeout = limit.moveTimeMilliseconds.map { .milliseconds($0) + searchGrace } ?? searchGrace * 12
        let result = try await search(game, options: ["MultiPV": String(count), "UCI_LimitStrength": "false"],
                                      go: go, timeout: timeout)

        // Bei Partieende ohne Matt/Patt (z. B. Wiederholung) ist die Zugzahl unbekannt.
        let legal = game.legalMoves.count
        let expected = legal > 0 ? min(count, legal) : count
        var byDepth: [Int: [Int: EngineLine]] = [:]
        var latest: [Int: EngineLine] = [:]
        for info in result.infos {
            let line = EngineLine(score: info.score, pv: info.pv, depth: info.depth)
            latest[info.multiPV] = line
            // Bricht die Suche ab, nennt Stockfish zum Schluss Züge der vorigen Tiefe noch einmal, neu gereiht.
            // Darübergeschrieben stünde ein Zug doppelt da, und ein anderer fehlte.
            if (byDepth[info.depth]?.count ?? 0) < expected { byDepth[info.depth, default: [:]][info.multiPV] = line }
        }
        let complete = byDepth.filter { $0.value.count >= expected }.max { $0.key < $1.key }?.value
        let lines = (complete ?? latest).sorted { $0.key < $1.key }.map(\.value)
        guard !lines.isEmpty else { throw EngineError.failed("Keine Bewertung erhalten") }
        return PositionEvaluation(lines: lines)
    }

    // MARK: - Suche

    private func search(
        _ game: ChessGame, options: [String: String], go: String, timeout: Duration
    ) async throws -> (best: ChessMove?, infos: [UCIInfo]) {
        try await acquire()
        defer { release() }
        try await ensureStarted()
        try Task.checkCancellation()
        for (name, value) in options.sorted(by: { $0.key < $1.key }) { await setOption(name, value) }
        // Alles vor `readyok` gehört nicht zu dieser Suche.
        try await synchronize()
        try Task.checkCancellation()

        var position = "position fen \(game.startFEN)"
        if !game.moves.isEmpty { position += " moves " + game.uciMoves.joined(separator: " ") }
        await transport.send(position)
        try Task.checkCancellation()

        lastID += 1
        let id = lastID
        return try await withTaskCancellationHandler {
            stopSent = false
            await transport.send(go)
            activeSearch = id
            defer {
                activeSearch = nil
                watchdog?.cancel()
                watchdog = nil
            }
            if Task.isCancelled { await requestStop(id) }
            var infos: [UCIInfo] = []
            while true {
                let message: UCIMessage
                do {
                    message = try await nextMessage(timeout: timeout)
                } catch {
                    await shutDown()
                    try Task.checkCancellation()
                    throw error
                }
                switch message {
                case .info(let info): infos.append(info)
                case .bestMove(let move):
                    try Task.checkCancellation()
                    return (move, infos)
                case .engineError(let reason):
                    await shutDown()
                    try Task.checkCancellation()
                    throw EngineError.failed(reason)
                case .uciOK, .readyOK: break
                }
            }
        } onCancel: {
            Task { await self.requestStop(id) }
        }
    }

    private func requestStop(_ id: Int) async {
        guard activeSearch == id, !stopSent else { return }
        stopSent = true
        // Bleibt `bestmove` aus, darf die Warteschlange nicht hängen.
        watchdog = Task { [searchGrace] in
            try? await Task.sleep(for: searchGrace)
            if !Task.isCancelled { expireSearch(id) }
        }
        await transport.send("stop")
    }

    private func expireSearch(_ id: Int) {
        guard activeSearch == id else { return }
        if reader == nil {
            inbox.append(.engineError("Zeitüberschreitung"))
        } else {
            failReader(EngineError.failed("Zeitüberschreitung"))
        }
    }

    // MARK: - Engine-Zustand

    private func ensureStarted() async throws {
        guard !started else { return }
        if pump == nil {
            let lines = transport.lines
            pump = Task { [weak self] in
                for await line in lines { await self?.receive(line) }
                await self?.failReader(EngineError.failed("Engine beendet"))
            }
        }
        inbox.removeAll()
        sentOptions.removeAll()
        await transport.start()
        do {
            await transport.send("uci")
            try await wait(for: .uciOK)
            await setOption("Threads", String(threads))
            await setOption("Hash", String(hashMB))
            try await synchronize()
        } catch {
            await transport.stop()
            throw error
        }
        started = true
    }

    private func shutDown() async {
        started = false
        inbox.removeAll()
        await transport.stop()
    }

    private func setOption(_ name: String, _ value: String) async {
        guard sentOptions[name] != value else { return }
        sentOptions[name] = value
        await transport.send("setoption name \(name) value \(value)")
    }

    private func synchronize() async throws {
        await transport.send("isready")
        do {
            try await wait(for: .readyOK)
        } catch {
            if started { await shutDown() }
            throw error
        }
    }

    private func wait(for expected: UCIMessage) async throws {
        while true {
            let message = try await nextMessage(timeout: handshakeTimeout)
            if message == expected { return }
            if case .engineError(let reason) = message { throw EngineError.failed(reason) }
        }
    }

    // MARK: - Zeilen

    private func receive(_ line: String) {
        guard let message = UCIParser.parse(line) else { return }
        if let reader {
            self.reader = nil
            reader.timer.cancel()
            reader.continuation.resume(returning: message)
        } else {
            inbox.append(message)
        }
    }

    private func nextMessage(timeout: Duration) async throws -> UCIMessage {
        if !inbox.isEmpty { return inbox.removeFirst() }
        lastID += 1
        let id = lastID
        return try await withCheckedThrowingContinuation { continuation in
            let timer = Task {
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { expireReader(id) }
            }
            reader = (id, continuation, timer)
        }
    }

    private func expireReader(_ id: Int) {
        guard reader?.id == id else { return }
        failReader(EngineError.failed("Zeitüberschreitung"))
    }

    private func failReader(_ error: any Error) {
        guard let reader else { return }
        self.reader = nil
        reader.timer.cancel()
        reader.continuation.resume(throwing: error)
    }

    // MARK: - Warteschlange

    private func acquire() async throws {
        try Task.checkCancellation()
        if !busy {
            busy = true
            return
        }
        lastID += 1
        let id = lastID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    queue.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
        // Die Sperre kann übergeben worden sein, bevor der Abbruch ankam.
        if Task.isCancelled {
            release()
            throw CancellationError()
        }
    }

    private func cancelWaiter(_ id: Int) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func release() {
        if queue.isEmpty {
            busy = false
        } else {
            queue.removeFirst().continuation.resume()
        }
    }
}
