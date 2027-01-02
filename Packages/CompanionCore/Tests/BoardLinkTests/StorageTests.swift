import ChessDomain
import Synchronization
import Testing
@testable import BoardLink

/// Spielt das Brett: beantwortet Befehle so, wie es die Protokollquellen beschreiben.
private final class FakeBoard: Sendable {
    struct State {
        var games: [[Placement]]
        var isInStorage = false
        var sent: [[UInt8]] = []
        var storage: ChessnutStorage?
    }

    struct Quirks: Sendable {
        var fileChannel = ChessnutStorage.Channel.file
        var dropsEnd = false
        var dropsPlacements = 0
        var announcesSize = true
        var waitsForRealtime = false
        var ignoresDelete = false
        var isSilent = false
    }

    let state: Mutex<State>
    let quirks: Quirks

    init(_ games: [[Placement]], _ quirks: Quirks = Quirks()) {
        state = Mutex(State(games: games))
        self.quirks = quirks
    }

    var sent: [[UInt8]] { state.withLock { $0.sent } }
    var games: Int { state.withLock { $0.games.count } }

    func makeStorage() -> ChessnutStorage {
        // Auf einem ausgelasteten Rechner bleibt eine Antwort auch mal Sekunden liegen. Kurz ist die Frist nur, wo der Test ihr Ende abwartet.
        let staysSilent = quirks.waitsForRealtime || quirks.ignoresDelete || quirks.isSilent
        let timing = ChessnutStorage.Timing(settle: .milliseconds(5), answer: .seconds(staysSilent ? 6 : 60), stall: .seconds(quirks.dropsEnd ? 2 : 60))
        let storage = ChessnutStorage(timing: timing) { [self] in answer($0) }
        state.withLock { $0.storage = storage }
        return storage
    }

    private func answer(_ command: [UInt8]) {
        let (packets, storage) = state.withLock { state -> ([(ChessnutStorage.Channel, [UInt8])], ChessnutStorage?) in
            state.sent.append(command)
            guard !quirks.isSilent else { return ([], nil) }
            var packets: [(ChessnutStorage.Channel, [UInt8])] = []
            switch command {
            case ChessnutCodec.storedGamesCommand: packets = [(.response, [0x32, 0x01, UInt8(state.games.count)])]
            case ChessnutCodec.storageCommand:
                state.isInStorage = true
                packets = [(.response, [0x23, 0x01, 0x00])]
            case ChessnutCodec.realtimeCommand:
                if quirks.waitsForRealtime, state.isInStorage, state.sent.suffix(2).first == ChessnutCodec.readGameCommand { packets = file(state) }
                state.isInStorage = false
                packets.append((.placement, ChessnutCodec.encodePlacement(.empty)))
            case ChessnutCodec.readGameCommand where state.isInStorage && !quirks.waitsForRealtime: packets = file(state)
            case ChessnutCodec.deleteGameCommand where state.isInStorage && !quirks.ignoresDelete:
                state.games.removeLast()
                // Nicht jede Firmware bestätigt das Löschen.
                if !quirks.waitsForRealtime { packets = [(.response, [0x23, 0x01, 0x00])] }
            default: break
            }
            return (packets, state.storage)
        }
        for (channel, packet) in packets { storage?.receive(packet, on: channel) }
    }

    private func file(_ state: State) -> [(ChessnutStorage.Channel, [UInt8])] {
        let placements = state.games.last ?? []
        let size = placements.count * 38
        var packets: [(ChessnutStorage.Channel, [UInt8])] = quirks.announcesSize ? [(.response, [0x36, 0x02, UInt8(size & 0xFF), UInt8(size >> 8)])] : []
        packets.append((.response, [0x37, 0x01, 0xBE]))
        packets += placements.dropLast(quirks.dropsPlacements).map { (quirks.fileChannel, ChessnutCodec.encodePlacement($0)) }
        if !quirks.dropsEnd { packets.append((.response, [0x37, 0x01, 0xED])) }
        return packets
    }
}

@Suite struct StorageTests {
    let older = [Placement.start, Placement(fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR")!]
    let newer = [Placement.start, Placement(fen: "rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR")!]

    @Test(arguments: [ChessnutStorage.Channel.file, .response, .placement]) func readsAndDeletesNewestFirst(_ channel: ChessnutStorage.Channel) async throws {
        let board = FakeBoard([older, newer], .init(fileChannel: channel))
        let storage = board.makeStorage()
        #expect(try await storage.readNewestGame() == BoardRecording(newer))
        #expect(board.games == 2, "Lesen löscht nichts")
        #expect(!board.sent.contains(ChessnutCodec.deleteGameCommand))
        #expect(board.sent.last == ChessnutCodec.realtimeCommand)
        try await storage.deleteNewestGame()
        #expect(try await storage.readNewestGame() == BoardRecording(older))
        try await storage.deleteNewestGame()
        #expect(try await storage.readNewestGame() == nil)
        #expect(board.games == 0)
    }

    @Test func sizeIsOptional() async throws {
        #expect(try await FakeBoard([older], .init(announcesSize: false)).makeStorage().readNewestGame() == BoardRecording(older))
    }

    @Test func fileComesAfterLeavingStorage() async throws {
        let board = FakeBoard([older], .init(waitsForRealtime: true))
        let storage = board.makeStorage()
        #expect(try await storage.readNewestGame() == BoardRecording(older))
        try await storage.deleteNewestGame()
        #expect(board.games == 0)
    }

    @Test(arguments: [FakeBoard.Quirks(dropsEnd: true), .init(dropsPlacements: 1), .init(dropsPlacements: 2, announcesSize: false)])
    fileprivate func incompleteFileIsRejected(_ quirks: FakeBoard.Quirks) async {
        let board = FakeBoard([older], quirks)
        let storage = board.makeStorage()
        await #expect(throws: BoardStorageError.incomplete) { try await storage.readNewestGame() }
        #expect(board.sent.last == ChessnutCodec.realtimeCommand, "Das Brett darf nicht im Speichermodus hängen bleiben")
    }

    @Test func reportsWhatWentWrong() async {
        let stubborn = FakeBoard([older], .init(ignoresDelete: true)).makeStorage()
        await #expect(throws: BoardStorageError.notDeleted) { try await stubborn.deleteNewestGame() }
        let silent = FakeBoard([older], .init(isSilent: true)).makeStorage()
        await #expect(throws: BoardStorageError.noAnswer) { try await silent.readNewestGame() }
    }

    @Test func lostConnectionEndsTheWait() async {
        let storage = ChessnutStorage(timing: .init(answer: .seconds(30))) { _ in }
        let result = Task { try await storage.readNewestGame() }
        try? await Task.sleep(for: .milliseconds(50))
        storage.interrupt()
        await #expect(throws: BoardStorageError.notConnected) { try await result.value }
    }
}
