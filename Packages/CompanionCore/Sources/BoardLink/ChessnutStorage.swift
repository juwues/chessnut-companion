import ChessDomain

/// Gespräch mit dem Partiespeicher des Bretts, ohne Bluetooth selbst zu kennen.
/// Reihenfolge und Zeiten stammen aus dem EasyLinkSDK des Herstellers und aus chessnut-rust.
public actor ChessnutStorage {
    public enum Channel: Sendable { case response, file, placement }

    public struct Timing: Sendable {
        /// Nach dem Wechsel der Betriebsart überhört das Brett kurz alles.
        public var settle: Duration
        public var answer: Duration
        /// So lange darf die Übertragung stocken.
        public var stall: Duration

        public init(settle: Duration = .milliseconds(700), answer: Duration = .seconds(3), stall: Duration = .seconds(6)) {
            self.settle = settle
            self.answer = answer
            self.stall = stall
        }
    }

    private struct Transfer {
        var isOpen = false
        var isClosed = false
        var expected: Int?
        var received = 0
        var placements: [Placement] = []
        /// Stellungen auf dem Kanal für Echtzeit. Sie zählen nur, wenn sonst nichts ankam.
        var livePlacements: [Placement] = []
    }

    private let send: @Sendable ([UInt8]) -> Void
    private let timing: Timing
    private let incoming: AsyncStream<(Channel, [UInt8])?>.Continuation
    private var transfer = Transfer()
    private var count: Int?
    private var isAcknowledged = false
    private var isBusy = false
    private var isInterrupted = false
    private var lastPacket = ContinuousClock.now

    /// `send` reiht einen Befehl ein und kehrt sofort zurück.
    public init(timing: Timing = .init(), send: @escaping @Sendable ([UInt8]) -> Void) {
        self.send = send
        self.timing = timing
        // Ein Strom statt einzelner Tasks, damit die Pakete ihre Reihenfolge behalten.
        let (stream, continuation) = AsyncStream.makeStream(of: (Channel, [UInt8])?.self)
        incoming = continuation
        Task { [weak self] in
            for await packet in stream { await self?.handle(packet) }
        }
    }

    deinit { incoming.finish() }

    public nonisolated func receive(_ packet: [UInt8], on channel: Channel) { incoming.yield((channel, packet)) }

    /// Die Verbindung ist weg, wer gerade wartet, bekommt `notConnected`.
    public nonisolated func interrupt() { incoming.yield(nil) }

    // MARK: - Lesen und Löschen

    public func readNewestGame() async throws(BoardStorageError) -> BoardRecording? {
        try begin()
        defer { isBusy = false }
        guard try await storedGames() > 0 else { return nil }
        let result: Result<BoardRecording, BoardStorageError>
        do { result = .success(try await transferGame()) } catch { result = .failure(error) }
        await leaveStorage()
        return try result.get()
    }

    public func deleteNewestGame() async throws(BoardStorageError) {
        try begin()
        defer { isBusy = false }
        let before = try await storedGames()
        await enterStorage()
        isAcknowledged = false
        send(ChessnutCodec.deleteGameCommand)
        // Nicht jede Firmware bestätigt. Ob es geklappt hat, sagt erst die Anzahl.
        let answered = try? await wait(timing.answer) { self.isAcknowledged }
        await leaveStorage()
        guard answered != nil else { throw .notConnected }
        guard try await storedGames() < before else { throw .notDeleted }
    }

    private func begin() throws(BoardStorageError) {
        guard !isBusy else { throw .busy }
        isBusy = true
        isInterrupted = false
    }

    private func storedGames() async throws(BoardStorageError) -> Int {
        count = nil
        send(ChessnutCodec.storedGamesCommand)
        _ = try await wait(timing.answer) { self.count != nil }
        guard let count else { throw .noAnswer }
        return count
    }

    private func transferGame() async throws(BoardStorageError) -> BoardRecording {
        await enterStorage()
        transfer = Transfer()
        send(ChessnutCodec.prepareReadingCommand)
        send(ChessnutCodec.readGameCommand)
        if try await !wait(timing.answer, { self.transfer.isOpen }) {
            // Manche Firmware gibt die Datei erst beim Verlassen des Speichermodus heraus.
            send(ChessnutCodec.realtimeCommand)
            guard try await wait(timing.answer, { self.transfer.isOpen }) else { throw .noAnswer }
        }
        while !transfer.isClosed {
            let seen = lastPacket
            guard try await wait(timing.stall, { self.transfer.isClosed || self.lastPacket != seen }) else { throw .incomplete }
        }
        let placements = transfer.placements.isEmpty ? transfer.livePlacements : transfer.placements
        // Eine leere Datei heißt eher, dass die Stellungen woanders ankamen, als dass nichts gespielt wurde.
        guard !placements.isEmpty, transfer.received >= transfer.expected ?? 0 else { throw .incomplete }
        return BoardRecording(placements)
    }

    private func enterStorage() async {
        send(ChessnutCodec.storageCommand)
        try? await Task.sleep(for: timing.settle)
    }

    private func leaveStorage() async {
        send(ChessnutCodec.realtimeCommand)
        try? await Task.sleep(for: timing.settle)
    }

    /// `false`, wenn die Zeit um ist.
    private func wait(_ limit: Duration, _ condition: () -> Bool) async throws(BoardStorageError) -> Bool {
        let deadline = ContinuousClock.now + limit
        while !condition() {
            if isInterrupted { throw .notConnected }
            guard ContinuousClock.now < deadline, (try? await Task.sleep(for: .milliseconds(20))) != nil else { return false }
        }
        return true
    }

    // MARK: - Empfang

    private func handle(_ received: (Channel, [UInt8])?) {
        guard let (channel, packet) = received else {
            isInterrupted = true
            return
        }
        if channel == .response {
            if let stored = ChessnutCodec.parseStoredGames(packet) { count = stored }
            if packet.first == 0x23 { isAcknowledged = true }
            if let size = ChessnutCodec.parseFileSize(packet) { transfer.expected = size }
            if ChessnutCodec.opensFile(packet) {
                transfer.isOpen = true
                lastPacket = .now
                return
            }
            if ChessnutCodec.closesFile(packet), transfer.isOpen { transfer.isClosed = true }
        }
        guard transfer.isOpen, !transfer.isClosed else { return }
        guard channel != .response || packet.first == 0x01 else { return }
        lastPacket = .now
        transfer.received += 1
        // Eine einzelne unlesbare Stellung überbrückt die Zugerkennung.
        guard let placement = try? ChessnutCodec.decodeStoredPlacement(packet) else { return }
        if channel == .placement { transfer.livePlacements.append(placement) } else { transfer.placements.append(placement) }
    }
}
