import ChessDomain

public enum BoardConnectionState: Hashable, Sendable {
    case disconnected
    case bluetoothOff
    case unauthorized
    case scanning
    case connecting(name: String)
    case connected(name: String)
    /// Verbindung ging ungewollt verloren; die App versucht es weiter.
    case reconnecting(name: String)

    public var isConnected: Bool { if case .connected = self { true } else { false } }
}

public enum BoardEvent: Hashable, Sendable {
    case state(BoardConnectionState)
    case placement(Placement)
    case battery(percent: Int, isCharging: Bool)
    /// So viele ohne App gespielte Partien liegen auf dem Brett.
    case storedGames(Int)
}

/// Was das Brett ohne App aufgezeichnet hat: jede Stellung nach jedem Anheben und Absetzen, in Brettkoordinaten.
/// Uhrzeit, Seite am Zug und Ergebnis kennt das Brett nicht.
public struct BoardRecording: Hashable, Sendable {
    public var placements: [Placement]
    public init(_ placements: [Placement]) { self.placements = placements }
}

public enum BoardStorageError: Error, Hashable, Sendable {
    case notConnected
    /// Es läuft schon ein Zugriff auf den Speicher.
    case busy
    case noAnswer
    /// Die Übertragung brach ab. Auf dem Brett ist noch alles da.
    case incomplete
    /// Das Brett hat die Aufzeichnung behalten, an die davor kommt man so nicht heran.
    case notDeleted
}

/// Verbindung zu einem Brett. Implementierungen: CoreBluetooth in der App, `SimulatedBoard` in Tests und Demo.
public protocol BoardConnection: AnyObject, Sendable {
    var events: AsyncStream<BoardEvent> { get }
    func connect() async
    func disconnect() async
    func setLEDs(_ pattern: LEDPattern) async
    func play(_ tone: BoardTone) async
    /// Die zuletzt aufgezeichnete Partie, `nil` bei leerem Speicher. Sie bleibt auf dem Brett.
    func readNewestGame() async throws(BoardStorageError) -> BoardRecording?
    /// Löscht endgültig, was `readNewestGame` liefert. Erst danach ist die Partie davor lesbar.
    func deleteNewestGame() async throws(BoardStorageError)
}

/// Menge leuchtender Felder. Die LEDs des Go sind einfarbig und kennen nur an und aus.
public struct LEDPattern: Hashable, Sendable {
    public var squares: Set<Square>
    public init(_ squares: Set<Square> = []) { self.squares = squares }
    public static let off = LEDPattern()
}

/// Ton aus dem Lautsprecher des Bretts.
public struct BoardTone: Hashable, Sendable {
    public var hertz: UInt16
    public var milliseconds: UInt16
    public init(hertz: UInt16, milliseconds: UInt16) {
        self.hertz = hertz
        self.milliseconds = milliseconds
    }

    public static let opponentMove = BoardTone(hertz: 1000, milliseconds: 120)
    /// Tiefer und länger, damit er sich ohne Blick aufs Brett unterscheidet.
    public static let attention = BoardTone(hertz: 500, milliseconds: 300)
}

/// Was die App gerade vom Brett erwartet und was es zeigt.
public enum BoardSyncStatus: Hashable, Sendable {
    /// Brett und Partie stimmen überein.
    case inSync
    /// Nutzer hat eine Figur angehoben; Ziele sind legale Zielfelder.
    case lifted(Square, targets: [Square])
    /// Gegnerzug muss auf dem Brett nachgezogen werden.
    case executeOpponentMove(ChessMove)
    /// Felder, die nicht zur Partie passen.
    case mismatch([Square])
    /// Jemand hat auf dem Brett einen Zug versucht, der nicht erlaubt ist. `squares` sind die Felder, die deshalb nicht passen.
    case forbiddenMove(ChessMove, squares: [Square])
    /// Beim Berichtigen ist eine Figur in der Hand. `on` ist ihr Feld, `nil`, wenn sie nicht gebraucht wird.
    case placing(Piece, from: Square, on: Square?)
}

public enum BoardSyncOutput: Hashable, Sendable {
    case status(BoardSyncStatus)
    case leds(LEDPattern)
    /// Nutzer hat einen legalen Zug vollständig ausgeführt.
    case playerMove(ChessMove)
    /// Nutzer hat seinen letzten Zug auf dem Brett zurückgestellt, bevor der Gegner gezogen hat.
    /// Folgt darauf `playerMove`, tritt dieser Zug an seine Stelle: Aus dem Turmzug ist eine Rochade geworden.
    case takeBack
}
