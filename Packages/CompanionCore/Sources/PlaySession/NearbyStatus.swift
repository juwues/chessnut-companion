import ChessDomain

/// Was die App zur Verbindung mit dem anderen iPhone sagt.
extension NearbyPlay.Contact {
    /// Steht unter dem Namen des anderen, solange jeder am eigenen Gerät spielt.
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

/// Meldung unter dem Brett, wenn die Verbindung die Partie aufhält oder sie gerade umgezogen ist.
public struct ContactNote: Equatable, Sendable {
    public var title: String
    public var detail: String
    /// Ist der andere nur langsam, wäre ein Umzug übereilt.
    public var offer: Offer?

    /// Wohin die Partie von hier aus umziehen kann.
    public enum Offer: Sendable {
        /// Beide an dieses Gerät.
        case together
        /// Jeder ans eigene.
        case apart
    }
}

extension NearbyPlay {
    /// Der andere mitten im Satz, auch ohne Namen.
    private var partner: String { partnerName ?? "dein Gegenüber" }
    private var capitalizedPartner: String { partnerName ?? "Dein Gegenüber" }
    private var toPartner: String { partnerName ?? "deinem Gegenüber" }

    /// Das andere iPhone, etwa „Annas Gerät“, im Nominativ und im Dativ.
    private var device: (nominative: String, dative: String) {
        guard let partnerName else { return ("das andere Gerät", "dem anderen Gerät") }
        let isSibilant = ["s", "ß", "x", "z"].contains { partnerName.lowercased().hasSuffix($0) }
        let device = partnerName + (isSibilant ? "’" : "s") + " Gerät"
        return (device, device)
    }
    /// „auf Annas Gerät“, „auf dem anderen Gerät“
    public var deviceDative: String { device.dative }
    private var capitalizedDevice: String { partnerName == nil ? "Das andere Gerät" : device.nominative }

    /// Steht unter dem Namen des anderen.
    public var contactTitle: String { place == .here ? "Zieht hier mit" : contact.title }

    /// Beide spielen hier, und das andere iPhone fehlt nur zum Zusehen. Warum, muss dann niemand lesen.
    public var shownProblem: Problem? { place == .here && !hasJustMoved && !isGathering ? nil : problem }

    /// Zusatz zu „Zusammen an diesem Gerät“.
    public var togetherNote: String { partnerName.map { "\($0) zieht hier mit" } ?? "Ihr zieht beide hier" }
    /// Zusatz zu „Jeder am eigenen Gerät“.
    public var apartNote: String { "\(capitalizedDevice) kommt wieder dazu" }
    public var gatheringTitle: String { "Hol \(partnerName ?? "das andere Gerät") wieder dazu" }
    public var gatheringTask: String { "Öffnet die Partie auch auf \(device.dative). Fehlt sie dort, scannt diesen Code mit der Kamera. Ihr macht genau hier weiter." }
    public var gatheringNote: String { "\(capitalizedDevice) wird über WLAN gesucht. Es geht von selbst los, sobald es da ist." }
    /// Überschrift über dem Stand des anderen iPhones.
    public var deviceTitle: String { partnerName == nil ? "Anderes Gerät" : device.nominative }

    public var contactNote: ContactNote? {
        switch place {
        case .apart: return absenceNote
        case .here:
            guard hasJustMoved, !isOver else { return nil }
            return ContactNote(title: "Ihr spielt jetzt beide hier", detail: isConnected ? "Auf \(device.dative) kann man zusehen."
                : "\(capitalizedDevice) übernimmt den Stand, sobald es wieder da ist.", offer: .apart)
        case .there:
            guard !isOver else { return nil }
            return ContactNote(title: "Ihr spielt auf \(device.dative) weiter", detail: isConnected ? "Zieht beide dort, hier siehst du jeden Zug." : "Hier steht der letzte bekannte Stand.",
                               offer: isConnected ? .apart : .together)
        }
    }

    private var absenceNote: ContactNote? {
        if isConnected {
            return isMoveStuck ? ContactNote(title: "Dein Zug ist unterwegs", detail: "Die Verbindung zu \(toPartner) ist gerade langsam. Du musst nichts tun.") : nil
        }
        guard isMissing else { return nil }
        if isOver {
            return isDelivered ? nil : ContactNote(title: "\(capitalizedPartner) hat das Ende noch nicht bekommen", detail: "Lass die Partie offen, bis ihr wieder verbunden seid.")
        }
        let (title, detail) = switch contact {
        case .away: ("\(capitalizedPartner) hat die Partie gerade nicht offen", "Es geht weiter, sobald \(partner) zurück ist.")
        case .lost: ("Verbindung zu \(toPartner) verloren", "Die App sucht von selbst weiter. Ist WLAN auf beiden Geräten an?")
        case .searching, .good, .weak: ("\(capitalizedPartner) wird gesucht", "Öffnet die Partie auf beiden Geräten. Ist WLAN überall an?")
        }
        return ContactNote(title: title, detail: ([detail] + [ownMoveNote].compactMap(\.self)).joined(separator: " "), offer: .together)
    }

    private var ownMoveNote: String? {
        if isOwnMoveNext { return "Deinen nächsten Zug kannst du schon machen." }
        return isDelivered ? nil : "Dein Zug ist gespeichert und kommt dann an."
    }

    /// Warum etwas nicht geht, wozu der andere da sein muss. Steht unter dem, was gesperrt ist.
    public var waitReason: String? { isConnected ? nil : "Sobald \(partner) wieder da ist" }
    public var returnNote: String { "\(capitalizedPartner) ist wieder da" }
}
