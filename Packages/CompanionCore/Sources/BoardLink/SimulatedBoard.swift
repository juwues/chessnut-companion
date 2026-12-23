import ChessDomain
import Synchronization

/// Brett im Speicher für Tests und Demo. `events` hat genau einen Abnehmer.
public final class SimulatedBoard: BoardConnection {
    public static let name = "Chessnut Simulator"

    private struct State {
        var placement: Placement
        var isConnected = false
        var ledPatterns: [LEDPattern] = []
        var tones: [BoardTone] = []
    }

    public let events: AsyncStream<BoardEvent>
    private let continuation: AsyncStream<BoardEvent>.Continuation
    private let state: Mutex<State>

    public init(placement: Placement = .start) {
        (events, continuation) = AsyncStream.makeStream(of: BoardEvent.self)
        state = Mutex(State(placement: placement))
    }

    public var placement: Placement { state.withLock { $0.placement } }
    public var ledPatterns: [LEDPattern] { state.withLock { $0.ledPatterns } }
    public var tones: [BoardTone] { state.withLock { $0.tones } }
    public var leds: LEDPattern { ledPatterns.last ?? .off }

    public func connect() async {
        state.withLock {
            $0.isConnected = true
            continuation.yield(.state(.connected(name: Self.name)))
            continuation.yield(.placement($0.placement))
        }
    }

    public func disconnect() async {
        state.withLock {
            $0.isConnected = false
            continuation.yield(.state(.disconnected))
        }
    }

    public func setLEDs(_ pattern: LEDPattern) async {
        state.withLock { $0.ledPatterns.append(pattern) }
    }

    public func play(_ tone: BoardTone) async {
        state.withLock { $0.tones.append(tone) }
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
