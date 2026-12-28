import ChessDomain

/// Was man dem Gegner am anderen Gerät vorschlagen kann.
public enum RemoteOffer: String, Codable, Sendable {
    case draw, takeback
    /// Nur zwischen zwei iPhones. Bei Lichess fordert man stattdessen neu heraus.
    case rematch
}

/// Stand der Partie, den ausstehenden eigenen Zug eingeschlossen.
public struct RemoteSnapshot {
    public var moves: [ChessMove]
    /// Ergebnis, das die Verbindung kennt. `nil`: Es folgt höchstens aus der Stellung.
    var outcome: (ChessGame) -> GameOutcome?
    var isAborted = false
    /// `nil`, wenn die Zeit auf diesem Gerät gemessen wird.
    var clock: GameClock?
}

/// Verbindung zu einem Gegner, der an einem anderen Gerät sitzt. Der eigene Zug steht sofort auf dem Brett und gilt als ausstehend,
/// bis er bestätigt ist. Nach einem Abbruch wird er nachgereicht.
@MainActor
public protocol RemotePlay: AnyObject {
    var isConnected: Bool { get }
    /// Der gemeinsame Stand ist bekannt. Vorher lässt sich nicht ziehen.
    var isSynced: Bool { get }
    /// Ob gerade jemandes Zeit laufen kann.
    var isTimeRunning: Bool { get }
    /// Was der Gegner vorschlägt.
    var offer: RemoteOffer? { get }
    /// Was du vorgeschlagen hast.
    var asked: RemoteOffer? { get }
    /// So oft wurde etwas zurückgenommen, siehe `NearbyGame.takebacks`.
    var takebacks: Int { get }
    var onSnapshot: ((RemoteSnapshot) -> Void)? { get set }

    func connect()
    func disconnect()
    func setInBackground(_ isInBackground: Bool)
    /// `ply`: Halbzüge vor diesem Zug.
    func send(_ move: ChessMove, ply: Int)
    func resign()
    func ask(for offer: RemoteOffer)
    func answer(_ isAccepted: Bool)
}
