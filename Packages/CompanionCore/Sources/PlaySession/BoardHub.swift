import BoardLink
import ChessDomain
import Observation

/// Was der Nutzer am Brett sehen und hören möchte.
public struct BoardOptions: Equatable, Sendable {
    /// Beim Anheben leuchten die Felder, auf die die Figur ziehen darf.
    public var showsLegalTargets: Bool
    /// Der Gegnerzug blinkt, bis er ausgeführt ist. Heller oder dunkler kann das Brett nicht.
    public var blinksOpponentMove: Bool
    public var playsTones: Bool

    public init(showsLegalTargets: Bool = false, blinksOpponentMove: Bool = false, playsTones: Bool = false) {
        self.showsLegalTargets = showsLegalTargets
        self.blinksOpponentMove = blinksOpponentMove
        self.playsTones = playsTones
    }
}

/// Lebt so lange wie die App und hält Verbindung, Akkustand und Abgleich mit der gerade offenen Partie.
@MainActor @Observable
public final class BoardHub {
    public private(set) var state: BoardConnectionState = .disconnected
    /// Das Brett, an dem gespielt wird. Nach einem Abbruch bleibt es das, bis man selbst trennt: Die App verbindet es von allein wieder.
    public var boardName: String? {
        switch state {
        case .connected(let name), .reconnecting(let name): name
        default: nil
        }
    }
    /// `nil` auch bei einem Brett, das die App nicht beim Namen kennt.
    public var model: BoardModel? { boardName.flatMap(BoardModel.init(name:)) }
    /// Das Brett ist noch nicht am echten geprüft, und gerade stört es niemanden, wenn es dafür leuchtet und klingt.
    public var offersCheck: Bool { state.isConnected && attached == nil && model?.isBeta == true }
    /// Die Verbindung ist abgebrochen und kommt von selbst wieder, sobald das Brett erreichbar ist.
    public var isReconnecting: Bool { boardName != nil && !state.isConnected }
    public private(set) var battery: (percent: Int, isCharging: Bool)?
    /// Partien, die ohne App gespielt wurden und noch auf dem Brett liegen.
    public private(set) var storedGames = 0
    /// So viele davon hat der Nutzer schon gesehen und auf dem Brett gelassen. Das Brett nennt nur die Anzahl.
    public var keptGames = 0 { didSet { if keptGames != oldValue { onKeptGames?(keptGames) } } }
    /// Damit sich die App den Stand über den Neustart hinaus merken kann.
    @ObservationIgnored public var onKeptGames: ((Int) -> Void)?
    /// Seit dem letzten Laden dazugekommen.
    public var newGames: Int { max(0, storedGames - keptGames) }
    /// Wie das Brett sie meldet, ohne Rücksicht darauf, wie herum aufgebaut ist.
    public private(set) var placement: Placement?
    /// Figuren stehen um 180° gedreht zur Beschriftung des Bretts. Bleibt auch nach der Partie bekannt.
    public private(set) var isRotated = false
    /// So herum gingen die LEDs zuletzt ans Brett.
    @ObservationIgnored private var isSentRotated = false
    /// Gesehen oder vom Nutzer gesagt, also nicht nur an den Bauern geschätzt.
    @ObservationIgnored private var isRotationKnown = false
    public private(set) var status: BoardSyncStatus = .inSync
    /// Eine begonnene Partie steht nach dem Verbinden oder Öffnen noch nicht auf dem Brett. Bis dahin zählen Züge dort nicht.
    public private(set) var isSettingUp = false
    /// Leuchtende Felder in Partiekoordinaten, für die Anzeige auf dem Bildschirm.
    public private(set) var litSquares: Set<Square> = []

    /// Es leuchtet gerade der Zug, zu dem der Coach rät.
    public private(set) var isShowingAdvice = false

    public var options = BoardOptions() {
        didSet {
            synchronizer.settings.showLegalTargets = options.showsLegalTargets
            updateBlinking()
        }
    }
    /// Dann hält iOS die App zwischen zwei Signalen vom Brett an. Blinkende LEDs könnten dunkel stehen bleiben, also leuchten sie durchgehend.
    @ObservationIgnored var isInBackground = false { didSet { if isInBackground != oldValue { updateBlinking() } } }
    public private(set) var isTesting = false

    /// Stellung auf dem Brett in Partiekoordinaten, Weiß steht auf Reihe 1 und 2.
    public var livePlacement: Placement? { isRotated ? placement?.rotated : placement }

    private let connection: any BoardConnection
    private(set) var synchronizer = BoardSynchronizer()
    private var attached: (game: ChessGame, side: Side?)?
    /// Felder, die der Abgleich leuchten lassen will, in Partiekoordinaten.
    @ObservationIgnored private var guided: Set<Square> = []
    @ObservationIgnored private var advice: ChessMove?
    @ObservationIgnored private var onMove: ((ChessMove) -> Void)?
    @ObservationIgnored private var onTakeBack: (() -> Void)?
    @ObservationIgnored private var onConnection: (() -> Void)?
    @ObservationIgnored private var onSetup: ((_ isNeeded: Bool) -> Void)?
    /// Gerade verbunden: So viele Felder darf die erste gemeldete Stellung abweichen, ohne dass aufgebaut werden muss.
    @ObservationIgnored private var setupTolerance: Int?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var blinker: Task<Void, Never>?
    @ObservationIgnored private var tester: Task<Void, Never>?
    /// Muster, das gerade blinkt, in Brettkoordinaten.
    @ObservationIgnored private var blinking: LEDPattern?
    /// Zugfolge, deren letzter Zug schon zu hören war.
    @ObservationIgnored private var announced: [String]?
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

    func readNewestGame() async throws(BoardStorageError) -> BoardRecording? { try await connection.readNewestGame() }
    func deleteNewestGame() async throws(BoardStorageError) { try await connection.deleteNewestGame() }

    /// Ordnet das Brett einer Partie zu, auch wenn noch keins verbunden ist. `onMove` meldet Züge, die auf dem Brett gespielt wurden,
    /// `onSetup`, dass die Stellung erst aufgebaut werden muss, und danach, dass sie steht oder das Brett getrennt ist.
    /// `onConnection` meldet, dass das Brett gekommen oder gegangen ist, `onTakeBack` einen zurückgestellten Zug. Ohne Angabe gilt Zurückstellen als Abweichung.
    public func attach(_ game: ChessGame, playerSide: Side?, onSetup: ((_ isNeeded: Bool) -> Void)? = nil, onTakeBack: (() -> Void)? = nil,
                       onConnection: (() -> Void)? = nil, onMove: @escaping (ChessMove) -> Void) {
        endSelfTest()
        self.onMove = onMove
        self.onSetup = onSetup
        self.onTakeBack = onTakeBack
        self.onConnection = onConnection
        synchronizer.allowsTakeBack = onTakeBack != nil
        attached = (game, playerSide)
        // Das Brett meldet sich nur bei Änderungen, also die bekannte Stellung gleich mitgeben.
        guard state.isConnected, let placement else { return }
        meet(placement, tolerance: 0)
    }

    /// Partie und Brett treffen aufeinander. Erst das Brett, sonst hielte der Abgleich den letzten Zug kurz für nicht ausgeführt.
    private func meet(_ placement: Placement, tolerance: Int) {
        guard let attached else { return }
        checkSetup(tolerance: tolerance)
        apply(synchronizer.board(placement, now: .now))
        apply(synchronizer.update(game: attached.game, playerSide: attached.side, now: .now))
    }

    public func update(_ game: ChessGame, playerSide: Side?) {
        attached = (game, playerSide)
        if game.isOver { isSettingUp = false }
        guard state.isConnected else { return }
        apply(synchronizer.update(game: game, playerSide: playerSide, now: .now))
    }

    /// Lässt Start und Ziel eines Zugs leuchten, bis `nil` kommt. Was am Brett zu tun ist, geht vor.
    public func advise(_ move: ChessMove?) {
        guard attached != nil, move != advice else { return }
        advice = move
        light()
    }

    /// Auf dem Bildschirm steht die Stellung vor dem letzten Zug, das Brett darf sie dann auch zeigen.
    func lookBack(_ isLookingBack: Bool) {
        guard attached != nil, state.isConnected else { return }
        apply(synchronizer.lookBack(isLookingBack, now: .now))
    }

    /// Kehrt zurück, sobald der Gegnerzug auf dem Brett steht oder keines mehr verbunden ist.
    func untilOpponentMoveIsPlayed() async {
        let isMissing = Observations { [weak self] in
            if let self, state.isConnected, case .executeOpponentMove = status { true } else { false }
        }
        for await isMissing in isMissing where !isMissing { return }
    }

    public func detach() {
        attached = nil
        advice = nil
        guided = []
        isShowingAdvice = false
        onMove = nil
        onSetup = nil
        onTakeBack = nil
        onConnection = nil
        isSettingUp = false
        timer?.cancel()
        let settings = synchronizer.settings
        synchronizer = BoardSynchronizer(settings: settings)
        status = .inSync
        litSquares = []
        announced = nil
        updateBlinking()
        ledQueue?.yield(.off)
    }

    // MARK: - Aufbauen

    private func checkSetup(tolerance: Int) {
        guard let target = attached?.game, !target.isOver, let placement else { return }
        let wrong = min(placement.differences(to: target.placement).count, placement.rotated.differences(to: target.placement).count)
        // Die Grundstellung kennt jeder, dafür hält die Partie nicht an. Bis vier Felder kann es schon der erste Zug sein.
        let isStart = target.placement == .start && target.moves.isEmpty
        guard wrong > (isStart ? 4 : tolerance) else { return }
        synchronizer.beginSetup()
        guard !isStart else { return }
        isSettingUp = true
        onSetup?(true)
    }

    private func endSetup() {
        guard isSettingUp else { return }
        isSettingUp = false
        onSetup?(false)
    }

    // MARK: - Selbsttest

    /// Lässt alle Reihen nacheinander leuchten und spielt einen Ton. Nur ohne laufende Partie.
    public func runSelfTest() {
        guard state.isConnected, attached == nil, !isTesting else { return }
        isTesting = true
        play(.opponentMove)
        tester = Task { [weak self] in
            for rank in 0..<8 {
                self?.showInSelfTest(Set(Square.allCases.filter { $0.rank == rank }))
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            self?.endSelfTest()
        }
    }

    /// Für `BoardCheck`. Mit `nil` ist die Prüfung vorbei.
    func showInCheck(_ squares: Set<Square>?) {
        guard let squares else { return endSelfTest() }
        guard state.isConnected, attached == nil else { return }
        isTesting = true
        showInSelfTest(squares)
    }

    func soundInCheck() {
        guard state.isConnected, attached == nil else { return }
        play(.opponentMove)
    }

    private func showInSelfTest(_ squares: Set<Square>) {
        litSquares = squares
        sendLEDs(rotated: isRotated)
    }

    private func endSelfTest() {
        guard isTesting else { return }
        tester?.cancel()
        isTesting = false
        litSquares = []
        ledQueue?.yield(.off)
    }

    private func play(_ tone: BoardTone) { Task { [connection] in await connection.play(tone) } }

    private func handle(_ event: BoardEvent) {
        switch event {
        case .state(let new):
            let wasConnected = state.isConnected
            let isReturning = isReconnecting
            state = new
            defer { if wasConnected != new.isConnected { onConnection?() } }
            if wasConnected, !new.isConnected {
                endSelfTest()
                battery = nil
                storedGames = 0
                placement = nil
                timer?.cancel()
                apply(synchronizer.reset())
            }
            if !wasConnected, new.isConnected {
                // Inzwischen kann es anders herum stehen.
                isRotationKnown = false
                // Nach einem Abbruch kann am Brett schon weitergezogen worden sein. Mehr als vier Felder ändert ein Zug nie.
                setupTolerance = isReturning && !isSettingUp ? 4 : 0
                guard attached != nil else { return }
                apply(synchronizer.reset())
                // Nach dem Verbinden kennt das Brett sein letztes LED-Muster nicht mehr.
                sendLEDs(rotated: synchronizer.isFlipped)
            }
            // Wer selbst trennt, spielt ohne Brett weiter. Nach einem Abbruch wird weiter aufgebaut.
            if boardName == nil { endSetup() }
        case .placement(let new):
            placement = new
            let tolerance = setupTolerance
            setupTolerance = nil
            if attached == nil {
                detectRotation(new)
            } else if let tolerance {
                meet(new, tolerance: tolerance)
            } else {
                apply(synchronizer.board(new, now: .now))
            }
        case .battery(let percent, let isCharging):
            battery = (percent, isCharging)
        case .storedGames(let count):
            storedGames = count
            // Am Brett gelöscht: Was danach kommt, ist wieder neu.
            keptGames = min(keptGames, count)
        }
    }

    private func apply(_ outputs: [BoardSyncOutput]) {
        var moves: [ChessMove] = [], hasNewPattern = false, isTakenBack = false
        let before = status
        for output in outputs {
            switch output {
            case .status(let new): status = new
            case .leds(let pattern):
                guided = synchronizer.isFlipped ? Set(pattern.squares.map(\.rotated)) : pattern.squares
                hasNewPattern = true
            case .playerMove(let move): moves.append(move)
            case .takeBack: isTakenBack = true
            }
        }
        // Vor der ersten Brettmeldung weiß der Abgleich noch nichts über die Drehung.
        if attached != nil, synchronizer.isFlipped || status == .inSync, placement != nil { isRotated = synchronizer.isFlipped }
        light(isForced: hasNewPattern)
        announce(after: before)
        updateBlinking()
        scheduleTick()
        if synchronizer.hasMatched {
            isRotationKnown = true
            endSetup()
        }
        // Wird aus einem Turmzug nachträglich eine Rochade, geht erst der Turmzug zurück.
        if isTakenBack { onTakeBack?() }
        for move in moves { onMove?(move) }
    }

    private func light(isForced: Bool = false) {
        let advised = advice.flatMap { move -> Set<Square>? in
            guard state.isConnected, !isSettingUp else { return nil }
            return switch status {
            case .inSync: [move.from, move.to]
            // Mit einer anderen Figur in der Hand gelten deren Zielfelder, wenn sie leuchten sollen.
            case .lifted(let square, _) where square == move.from || guided.isEmpty: [move.from, move.to]
            case .lifted, .executeOpponentMove, .mismatch, .forbiddenMove, .placing: nil
            }
        }
        let wanted = advised ?? guided
        isShowingAdvice = advised != nil
        // Wie herum das Brett steht, stellt sich manchmal erst heraus, wenn schon etwas leuchtet.
        guard isForced || wanted != litSquares || !wanted.isEmpty && synchronizer.isFlipped != isSentRotated else { return }
        litSquares = wanted
        sendLEDs(rotated: synchronizer.isFlipped)
    }

    private func announce(after before: BoardSyncStatus) {
        guard options.playsTones, let attached else { return }
        switch (before, status) {
        case (_, .executeOpponentMove) where announced != attached.game.uciMoves:
            announced = attached.game.uciMoves
            // Beim Fortsetzen einer Partie steht der Zug oft schon da, der Abgleich weiß es nur noch nicht.
            let target = attached.game.placement
            if placement != target, placement?.rotated != target { play(.opponentMove) }
        // Die Figur in der Hand wird nicht gebraucht.
        case (_, .placing(_, _, on: nil)) where before != status: play(.attention)
        case (.mismatch, .mismatch), (.forbiddenMove, .mismatch), (.placing, .mismatch): break
        case (_, .forbiddenMove) where before != status: play(.attention)
        case (_, .mismatch): play(.attention)
        default: break
        }
    }

    private func updateBlinking() {
        var wanted: LEDPattern?
        let blinks = switch status {
        // Blinken heißt: Hierhin gehört, was du in der Hand hast.
        case .placing(_, _, let goal): goal != nil
        case .executeOpponentMove: options.blinksOpponentMove
        case .inSync, .lifted, .mismatch, .forbiddenMove: false
        }
        if blinks, state.isConnected, !isInBackground {
            wanted = LEDPattern(synchronizer.isFlipped ? Set(litSquares.map(\.rotated)) : litSquares)
        }
        guard wanted != blinking else { return }
        blinker?.cancel()
        blinking = wanted
        guard let wanted else {
            // Vielleicht war gerade die dunkle Phase.
            sendLEDs(rotated: synchronizer.isFlipped)
            return
        }
        blinker = Task { [weak self] in
            var isOn = true
            while true {
                try? await Task.sleep(for: .milliseconds(isOn ? 700 : 400))
                guard !Task.isCancelled, let self else { return }
                isOn.toggle()
                self.ledQueue?.yield(isOn ? wanted : .off)
            }
        }
    }

    private func sendLEDs(rotated: Bool) {
        isSentRotated = rotated
        ledQueue?.yield(LEDPattern(rotated ? Set(litSquares.map(\.rotated)) : litSquares))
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

    /// Der Nutzer sagt, dass Weiß von der anderen Seite spielt (`Placement.couldBeTurned`). Während einer Partie klärt das der Abgleich.
    public func turn() {
        guard attached == nil else { return }
        isRotated.toggle()
        isRotationKnown = true
    }

    /// Ohne Partie ist nur die Grundstellung eindeutig. Sonst helfen die Bauern: Sind sie klar, gelten sie immer, sonst nur, solange niemand es besser weiß.
    private func detectRotation(_ placement: Placement) {
        let direct = placement.differences(to: .start).count, turned = placement.rotated.differences(to: .start).count
        if min(direct, turned) <= 4 {
            isRotated = turned < direct
            isRotationKnown = true
        } else if !isRotationKnown || placement.showsDirection, let isUpsideDown = placement.isUpsideDown {
            isRotated = isUpsideDown
        }
    }
}
