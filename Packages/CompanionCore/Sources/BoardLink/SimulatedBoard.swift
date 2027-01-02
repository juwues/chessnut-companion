import ChessDomain
import Synchronization

/// Brett im Speicher für Tests und Demo. `events` hat genau einen Abnehmer.
public final class SimulatedBoard: BoardConnection {
    public static let name = "Chessnut Simulator"

    private struct State {
        var placement: Placement
        var isConnected = false
        /// Zählt Verbinden und Trennen, damit eine abgebrochene Suche nicht doch noch verbindet.
        var attempt = 0
        var ledPatterns: [LEDPattern] = []
        var tones: [BoardTone] = []
        var recordings: [BoardRecording]
        var keepsRecordings = false
    }

    public let events: AsyncStream<BoardEvent>
    private let continuation: AsyncStream<BoardEvent>.Continuation
    private let name: String
    private let state: Mutex<State>
    private let searchTime: Duration
    private let isAllowed: Bool

    /// `recordings`: Speicher des Bretts, die neueste Partie zuletzt. `searchTime`: So lange dauert es, bis das Brett gefunden ist.
    /// `isAllowed`: Ob die App Bluetooth benutzen darf. `name`: Als dieses Brett gibt es sich aus.
    public init(name: String = SimulatedBoard.name, placement: Placement = .start, recordings: [BoardRecording] = [], searchTime: Duration = .zero, isAllowed: Bool = true) {
        self.name = name
        self.searchTime = searchTime
        self.isAllowed = isAllowed
        (events, continuation) = AsyncStream.makeStream(of: BoardEvent.self)
        state = Mutex(State(placement: placement, recordings: recordings))
    }

    public var placement: Placement { state.withLock { $0.placement } }
    public var ledPatterns: [LEDPattern] { state.withLock { $0.ledPatterns } }
    public var tones: [BoardTone] { state.withLock { $0.tones } }
    public var leds: LEDPattern { ledPatterns.last ?? .off }

    public func connect() async {
        guard isAllowed else { return report(.unauthorized) }
        let attempt = state.withLock {
            $0.attempt += 1
            if searchTime > .zero { continuation.yield(.state(.scanning)) }
            return $0.attempt
        }
        if searchTime > .zero { try? await Task.sleep(for: searchTime) }
        state.withLock {
            guard $0.attempt == attempt else { return }
            $0.isConnected = true
            continuation.yield(.state(.connected(name: name)))
            continuation.yield(.placement($0.placement))
            if !$0.recordings.isEmpty { continuation.yield(.storedGames($0.recordings.count)) }
        }
    }

    public func disconnect() async {
        state.withLock {
            $0.attempt += 1
            $0.isConnected = false
            continuation.yield(.state(.disconnected))
        }
    }

    /// Die Verbindung reißt ungewollt ab. `connect` stellt sie wieder her.
    public func loseConnection() {
        state.withLock {
            $0.isConnected = false
            continuation.yield(.state(.reconnecting(name: name)))
        }
    }

    /// Was unterwegs zur Verbindung passieren kann, etwa ausgeschaltetes Bluetooth.
    public func report(_ connection: BoardConnectionState) { continuation.yield(.state(connection)) }

    public func setLEDs(_ pattern: LEDPattern) async {
        state.withLock { $0.ledPatterns.append(pattern) }
    }

    public func play(_ tone: BoardTone) async {
        state.withLock { $0.tones.append(tone) }
    }

    public var recordings: [BoardRecording] { state.withLock { $0.recordings } }

    /// Als nähme das Brett das Löschen nicht an.
    public func keepRecordings(_ keeps: Bool = true) { state.withLock { $0.keepsRecordings = keeps } }

    public func readNewestGame() async throws(BoardStorageError) -> BoardRecording? {
        let (isConnected, newest) = state.withLock { ($0.isConnected, $0.recordings.last) }
        guard isConnected else { throw .notConnected }
        return newest
    }

    public func deleteNewestGame() async throws(BoardStorageError) {
        let problem: BoardStorageError? = state.withLock {
            guard $0.isConnected else { return .notConnected }
            guard !$0.keepsRecordings, $0.recordings.popLast() != nil else { return .notDeleted }
            continuation.yield(.storedGames($0.recordings.count))
            return nil
        }
        if let problem { throw problem }
    }

    public func setBattery(percent: Int, isCharging: Bool) {
        state.withLock {
            if $0.isConnected { continuation.yield(.battery(percent: percent, isCharging: isCharging)) }
        }
    }

    public func set(_ placement: Placement) {
        change { $0 = placement }
    }

    /// Hebt die Figur ab und gibt sie zurück.
    @discardableResult
    public func lift(_ square: Square) -> Piece? {
        let piece = placement[square]
        change { $0[square] = nil }
        return piece
    }

    public func place(_ piece: Piece, on square: Square) {
        change { $0[square] = piece }
    }

    /// Abheben und Absetzen als zwei Ereignisse, wie am echten Brett.
    public func move(from: Square, to: Square) {
        guard let piece = lift(from) else { return }
        place(piece, on: to)
    }

    private func change(_ body: (inout Placement) -> Void) {
        state.withLock {
            let before = $0.placement
            body(&$0.placement)
            if $0.isConnected, $0.placement != before { continuation.yield(.placement($0.placement)) }
        }
    }
}
