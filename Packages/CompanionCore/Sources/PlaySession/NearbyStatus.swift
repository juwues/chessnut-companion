import ChessDomain

/// Was die App zur Verbindung mit dem anderen iPhone sagt.
extension NearbyPlay.Contact {
    /// Steht immer unter dem Namen des anderen.
    public var title: String {
        switch self {
        case .searching: "Wird gesucht"
        case .good: "Verbunden"
        case .weak: "Verbindung ist schwach"
        case .away: "Gerade nicht da"
        case .lost: "Nicht verbunden"
        }
    }
}

/// Meldung unter dem Brett, wenn die Verbindung die Partie aufhält.
public struct ContactNote: Equatable, Sendable {
    public var title: String
    public var detail: String
    /// Ohne den anderen geht es an diesem Gerät weiter. Ist er nur langsam, wäre das übereilt.
    public var offersOneDevice = true
}

extension NearbyPlay {
    /// Der andere mitten im Satz, auch ohne Namen.
    private var partner: String { partnerName ?? "dein Gegenüber" }
    private var capitalizedPartner: String { partnerName ?? "Dein Gegenüber" }
    private var toPartner: String { partnerName ?? "deinem Gegenüber" }

    public var contactNote: ContactNote? {
        if isConnected {
            return isMoveStuck ? ContactNote(title: "Dein Zug ist unterwegs", detail: "Die Verbindung zu \(toPartner) ist gerade langsam. Du musst nichts tun.", offersOneDevice: false) : nil
        }
        guard isMissing else { return nil }
        if isOver {
            return isDelivered ? nil : ContactNote(title: "\(capitalizedPartner) hat das Ende noch nicht bekommen", detail: "Lass die Partie offen, bis ihr wieder verbunden seid.",
                                                   offersOneDevice: false)
        }
        let (title, detail) = switch contact {
        case .away: ("\(capitalizedPartner) hat die Partie gerade nicht offen", "Es geht weiter, sobald \(partner) zurück ist.")
        case .lost: ("Verbindung zu \(toPartner) verloren", "Die App sucht von selbst weiter. Ist WLAN auf beiden Geräten an?")
        case .searching, .good, .weak: ("\(capitalizedPartner) wird gesucht", "Öffnet die Partie auf beiden Geräten. Ist WLAN überall an?")
        }
        return ContactNote(title: title, detail: ([detail] + [ownMoveNote].compactMap(\.self)).joined(separator: " "))
    }

    private var ownMoveNote: String? {
        if isOwnMoveNext { return "Deinen nächsten Zug kannst du schon machen." }
        return isDelivered ? nil : "Dein Zug ist gespeichert und kommt dann an."
    }

    /// Warum etwas nicht geht, wozu der andere da sein muss. Steht unter dem, was gesperrt ist.
    public var waitReason: String? { isConnected ? nil : "Sobald \(partner) wieder da ist" }
    public var returnNote: String { "\(capitalizedPartner) ist wieder da" }
}
