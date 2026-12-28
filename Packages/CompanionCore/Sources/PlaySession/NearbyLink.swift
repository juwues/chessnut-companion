import Foundation

public enum NearbyLinkEvent: Equatable, Sendable {
    case connected
    case received(Data)
    case disconnected
    /// iOS verweigert den Zugriff auf das lokale Netzwerk, vielleicht nur, weil die Frage danach noch offen ist.
    case denied
}

/// Überträgt Nachrichten zwischen zwei iPhones, vollständig und in ihrer Reihenfolge, solange die Verbindung steht.
@MainActor
public protocol NearbyLink: AnyObject {
    var onEvent: ((NearbyLinkEvent) -> Void)? { get set }
    /// Wartet auf das andere iPhone und beginnt nach jedem Abbruch von vorn, bis `close` kommt.
    func open()
    func close()
    func send(_ message: Data)
}

/// Zwei Enden im selben Prozess, für Tests und die Demo.
public final class SimulatedNearbyLink: NearbyLink {
    public var onEvent: ((NearbyLinkEvent) -> Void)?
    /// Zählt nur an einem der beiden Enden.
    public var isReachable = true { didSet { settle() } }
    /// Verschluckt, was dieses Ende sendet, wie eine Verbindung, deren Abbruch noch niemand bemerkt hat. Gilt bis zur nächsten.
    public var losesMessages = false

    private weak var other: SimulatedNearbyLink?
    private var isOpen = false
    private var isConnected = false

    public init() {}

    public static func pair() -> (host: SimulatedNearbyLink, guest: SimulatedNearbyLink) {
        let host = SimulatedNearbyLink(), guest = SimulatedNearbyLink()
        (host.other, guest.other) = (guest, host)
        return (host, guest)
    }

    public func open() {
        isOpen = true
        settle()
    }

    public func close() {
        isOpen = false
        isConnected = false
        settle()
    }

    public func send(_ message: Data) {
        guard isConnected, !losesMessages, let other else { return }
        // Was vor dem Schließen losging, kommt noch an.
        Task { if other.isOpen { other.onEvent?(.received(message)) } }
    }

    private func settle() {
        guard let other else { return }
        let connects = isOpen && other.isOpen && isReachable && other.isReachable
        for end in [self, other] where end.isConnected != connects && (end.isOpen || !connects) {
            end.isConnected = connects
            if connects { end.losesMessages = false }
            Task { if end.isConnected == connects, end.isOpen { end.onEvent?(connects ? .connected : .disconnected) } }
        }
    }
}
