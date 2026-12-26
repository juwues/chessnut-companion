import ChessDomain
import Foundation
import LichessKit

/// Woran die App eine Partie bei Lichess wiedererkennt und was sie über den Gegner weiß.
public struct OnlineGame: Codable, Hashable, Sendable {
    public var id: String
    public var opponentName: String
    /// Gäste ohne Konto lassen sich nicht noch einmal herausfordern.
    public var isGuest: Bool
    public var opponentRating: Int?
    public var isRated: Bool
    /// Direkt herausgefordert statt über die Suche gefunden.
    public var isFriend: Bool

    public init(id: String, opponentName: String, isGuest: Bool = false, opponentRating: Int? = nil, isRated: Bool = false, isFriend: Bool = false) {
        self.id = id
        self.opponentName = opponentName
        self.isGuest = isGuest
        self.opponentRating = opponentRating
        self.isRated = isRated
        self.isFriend = isFriend
    }

    init(_ start: LichessGameStart) {
        self.init(id: start.id, opponentName: start.opponent.name, isGuest: start.opponent.id == nil, opponentRating: start.opponent.rating,
                  isRated: start.isRated, isFriend: start.isFriend)
    }

    public var url: URL? { URL(string: "https://lichess.org/\(id)") }
}

extension TimeControl {
    /// Lichess rechnet mit 40 Zügen, um das Tempo einer Partie einzuordnen.
    private var estimatedSeconds: Int { minutes * 60 + 40 * increment }

    /// Zufallsgegner vermittelt Lichess an Bretter erst ab Schnellschach, Freunde lassen sich auch zum Blitz herausfordern.
    public func isAllowedOnline(withStranger isStranger: Bool) -> Bool { estimatedSeconds >= (isStranger ? 480 : 180) }

    /// Voreinstellung online: Der Aufschlag lässt Zeit, den Gegnerzug am Brett auszuführen.
    public static let onlineStandard = TimeControl(minutes: 10, increment: 5)
}
