import BoardLink
import ChessDomain
import Observation

/// Lebt so lange wie die App und hält Verbindung, Akkustand und Abgleich mit der gerade offenen Partie.
@MainActor @Observable
public final class BoardHub {
    public private(set) var state: BoardConnectionState = .disconnected
    public private(set) var battery: (percent: Int, isCharging: Bool)?
    /// Wie das Brett sie meldet, ohne Rücksicht darauf, wie herum aufgebaut ist.
    public private(set) var placement: Placement?
    /// Figuren stehen um 180° gedreht zur Beschriftung des Bretts. Bleibt auch nach der Partie bekannt.
    public private(set) var isRotated = false
    public private(set) var status: BoardSyncStatus = .inSync
    /// Leuchtende Felder in Partiekoordinaten, für die Anzeige auf dem Bildschirm.
    public private(set) var litSquares: Set<Square> = []

    public var showsLegalTargets: Bool {
        get { synchronizer.settings.showLegalTargets }
        set { synchronizer.settings.showLegalTargets = newValue }
    }

    /// Stellung auf dem Brett in Partiekoordinaten, Weiß steht auf Reihe 1 und 2.
    public var livePlacement: Placement? { isRotated ? placement?.rotated : placement }

    private let connection: any BoardConnection
    private var synchronizer = BoardSynchronizer()
    private var attached: (game: ChessGame, side: Side?)?
    @ObservationIgnored private var onMove: ((ChessMove) -> Void)?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var ledQueue: AsyncStream<LEDPattern>.Continuation?

    public init(connection: any BoardConnection) {
        self.connection = connection
        // Eine Warteschlange, damit LED-Muster nie in falscher Reihenfolge ankommen.
        let (patterns, queue) = AsyncStream.makeStream(of: LEDPattern.self, bufferingPolicy: .bufferingNewest(1))
        ledQueue = queue
        Task { for await pattern in patterns { await connection.setLEDs(pattern) } }
        listener = Task { [weak self] in
            for await event in connection.events { self?.handle(event) }
        }
    }

    public func connect() { Task { await connection.connect() } }

    public func disconnect() {
        Task { await connection.disconnect() }
    }

    /// Verbindet das Brett mit einer Partie. `onMove` meldet Züge, die auf dem Brett gespielt wurden.
    public func attach(_ game: ChessGame, playerSide: Side?, onMove: @escaping (ChessMove) -> Void) {
        self.onMove = onMove
        update(game, playerSide: playerSide)
        // Das Brett meldet sich nur bei Änderungen, also die bekannte Stellung gleich mitgeben.
        if state.isConnected, let placement { apply(synchronizer.board(placement, now: .now)) }
    }

    public func update(_ game: ChessGame, playerSide: Side?) {
        attached = (game, playerSide)
        guard state.isConnected else { return }
        apply(synchronizer.update(game: game, playerSide: playerSide, now: .now))
    }

    public func detach() {
        attached = nil
        onMove = nil
        timer?.cancel()
        let settings = synchronizer.settings
        synchronizer = BoardSynchronizer(settings: settings)
        status = .inSync
        litSquares = []
        ledQueue?.yield(.off)
    }

    private func handle(_ event: BoardEvent) {
        switch event {
        case .state(let new):
            let wasConnected = state.isConnected
            state = new
            if wasConnected, !new.isConnected {
                battery = nil
                placement = nil
                timer?.cancel()
                apply(synchronizer.reset())
            } else if !wasConnected, new.isConnected, let attached {
                apply(synchronizer.reset())
                apply(synchronizer.update(game: attached.game, playerSide: attached.side, now: .now))
                // Nach dem Verbinden kennt das Brett sein letztes LED-Muster nicht mehr.
                sendLEDs()
            }
        case .placement(let new):
            placement = new
            if attached != nil { apply(synchronizer.board(new, now: .now)) } else { detectRotation(new) }
        case .battery(let percent, let isCharging):
            battery = (percent, isCharging)
        }
    }

    private func apply(_ outputs: [BoardSyncOutput]) {
        var moves: [ChessMove] = []
        for output in outputs {
            switch output {
            case .status(let new): status = new
            case .leds(let pattern):
                litSquares = synchronizer.isFlipped ? Set(pattern.squares.map(\.rotated)) : pattern.squares
                ledQueue?.yield(pattern)
            case .playerMove(let move): moves.append(move)
            }
        }
        // Vor der ersten Brettmeldung weiß der Abgleich noch nichts über die Drehung.
        if attached != nil, synchronizer.isFlipped || status == .inSync, placement != nil { isRotated = synchronizer.isFlipped }
        scheduleTick()
        for move in moves { onMove?(move) }
    }

    private func sendLEDs() {
        ledQueue?.yield(LEDPattern(synchronizer.isFlipped ? Set(litSquares.map(\.rotated)) : litSquares))
    }

    private func scheduleTick() {
        timer?.cancel()
        guard let deadline = synchronizer.nextDeadline else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.apply(self.synchronizer.tick(now: .now))
        }
    }

    /// Ohne Partie hilft nur die Grundstellung; alles andere lässt die bekannte Drehung stehen.
    private func detectRotation(_ placement: Placement) {
        let direct = placement.differences(to: .start).count, turned = placement.rotated.differences(to: .start).count
        if min(direct, turned) <= 4 { isRotated = turned < direct }
    }
}
