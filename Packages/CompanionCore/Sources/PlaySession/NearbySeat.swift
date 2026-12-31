import ChessDomain

/// Es gibt nur eine Partie, und sie zieht um: mal liegt sie auf beiden iPhones, mal auf einem, an dem dann beide ziehen.
struct NearbySeat: Codable, Hashable, Sendable {
    /// Nur dort wird gezogen, das andere iPhone schaut zu.
    enum Place: String, Codable, Sendable { case host, guest }

    /// `nil`: jeder am eigenen Gerät.
    var place: Place?
    /// Zählt jeden Umzug. Trafen sich die Geräte dazwischen nicht, gilt der spätere.
    var moves = 0

    func moved(to place: Place?) -> NearbySeat { NearbySeat(place: place, moves: moves + 1) }
}

/// Eine Stelle im Verlauf der Partie. Nach dem Zurücknehmen ist derselbe Zug eine andere.
struct NearbyMark: Codable, Hashable, Sendable {
    var moves: Int
    var takebacks: Int
}

/// Die iPhones treffen sich wieder, und mindestens eines hat die Partie inzwischen umgezogen. Beide rechnen das aus und kommen auf dasselbe.
enum NearbyMerge: Equatable {
    /// `keepsHost`: welcher Stand gilt.
    case settled(NearbySeat, keepsHost: Bool)
    /// Beide haben ohne einander weitergespielt. Auch wenn ein Stand den anderen nur fortsetzt, wissen allein die beiden, was gelten soll.
    case ask

    init(host: NearbyState, guest: NearbyState) {
        let hostSeat = host.seat ?? NearbySeat(), guestSeat = guest.seat ?? NearbySeat()
        // Ging nur die Bestätigung verloren, kennt eines der Geräte den gemeinsamen Stand nicht. Deshalb zählen beide Angaben.
        let shared = [host.shared, guest.shared]
        let hostWentOn = host.outcome != nil || !shared.contains(host.mark), guestWentOn = guest.outcome != nil || !shared.contains(guest.mark)
        let isLaterAtHost = hostSeat.moves >= guestSeat.moves, isSame = host.moves == guest.moves && host.outcome == guest.outcome
        guard isSame || hostWentOn != guestWentOn else {
            self = .ask
            return
        }
        // Haben beide sie zu sich geholt, bleibt sie dort, wo weitergespielt wurde.
        let staysAtHost = hostSeat.place != nil && guestSeat.place != nil && !isSame ? hostWentOn : isLaterAtHost
        self = .settled(NearbySeat(place: (staysAtHost ? hostSeat : guestSeat).place, moves: max(hostSeat.moves, guestSeat.moves) + 1), keepsHost: isSame ? isLaterAtHost : hostWentOn)
    }
}

/// Zwei verschiedene Stände derselben Partie, zwischen denen die beiden einmal wählen.
public struct NearbyConflict: Sendable {
    /// Der Stand dieses iPhones.
    public let own: ChessGame
    public let other: ChessGame
    let takebacks: Int
    /// Umzüge bis dahin.
    let moves: Int
}
