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

/// Beide iPhones haben ohne einander etwas geändert. Beide rechnen das aus und kommen auf dasselbe.
enum NearbyMerge: Equatable {
    /// `keepsHost`: welcher Stand gilt.
    case settled(NearbySeat, keepsHost: Bool)
    /// Keiner der beiden Stände setzt den anderen fort.
    case ask

    init(host: NearbyState, guest: NearbyState) {
        let hostSeat = host.seat ?? NearbySeat(), guestSeat = guest.seat ?? NearbySeat()
        let lead = host.moves.count - guest.moves.count
        let (longer, shorter) = lead >= 0 ? (host, guest) : (guest, host)
        guard longer.moves.starts(with: shorter.moves), shorter.outcome == nil || lead == 0 && [nil, shorter.outcome].contains(longer.outcome) else {
            self = .ask
            return
        }
        let isLaterAtHost = hostSeat.moves >= guestSeat.moves
        // Gleich weit gespielt: Dann zählt, ob einer sie beendet hat.
        let keepsHost = lead != 0 ? lead > 0 : (host.outcome == nil) != (guest.outcome == nil) ? host.outcome != nil : isLaterAtHost
        // Haben beide sie zu sich geholt, bleibt sie dort, wo weitergespielt wurde.
        let staysAtHost = hostSeat.place != nil && guestSeat.place != nil && lead != 0 ? keepsHost : isLaterAtHost
        self = .settled(NearbySeat(place: (staysAtHost ? hostSeat : guestSeat).place, moves: max(hostSeat.moves, guestSeat.moves) + 1), keepsHost: keepsHost)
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
