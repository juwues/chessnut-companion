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

extension GameRecord {
    /// Beendete Partie, die ohne die App bei Lichess gespielt wurde. `user`: Name des Kontos, aus dessen Sicht sie erzählt wird.
    /// `nil`, wenn er nicht mitgespielt hat oder die App solche Partien nicht kennt.
    public init?(_ archived: LichessArchivedGame, user: String) {
        let sides: [(side: Side, player: LichessPlayer, other: LichessPlayer)] = [(.white, archived.white, archived.black), (.black, archived.black, archived.white)]
        guard archived.isUsable, let seat = sides.first(where: { $0.player.id == user.lowercased() }),
              let game = try? ChessGame(refereed: archived.moves) else { return nil }
        self.init(online: OnlineGame(id: archived.id, opponentName: seat.other.name, isGuest: seat.other.id == nil, opponentRating: seat.other.rating,
                                     isRated: archived.isRated, isFriend: archived.isFriend), playerSide: seat.side)
        startedAt = archived.startedAt
        lastMoveAt = archived.lastMoveAt
        moves = game.moves.map(\.move)
        outcome = archived.outcome(of: game)
        clock = GameClock(archived)
    }
}

extension GameClock {
    /// Endstand der Uhren. `nil`, wenn die App diese Bedenkzeit nicht darstellen kann.
    init?(_ archived: LichessArchivedGame) {
        guard let initial = archived.clockInitial, initial > 0, initial % 60 == 0, archived.clocks.count > 1 else { return nil }
        // Weiß steht an den geraden Stellen.
        func left(_ side: Side) -> Duration {
            let last = archived.clocks.count - 1
            return .milliseconds(archived.clocks[last % 2 == (side == .white ? 0 : 1) ? last : last - 1] * 10)
        }
        self.init(control: TimeControl(minutes: initial / 60, increment: archived.clockIncrement), whiteLeft: left(.white), blackLeft: left(.black))
    }
}

extension TimeControl {
    /// Lichess rechnet mit 40 Zügen, um das Tempo einer Partie einzuordnen.
    private var estimatedSeconds: Int { minutes * 60 + 40 * increment }

    /// Zufallsgegner vermittelt Lichess an Bretter erst ab Schnellschach, Freunde lassen sich auch zum Blitz herausfordern.
    public func isAllowedOnline(withStranger isStranger: Bool) -> Bool { estimatedSeconds >= (isStranger ? 480 : 180) }

    /// Voreinstellung online: Der Aufschlag lässt Zeit, den Gegnerzug am Brett auszuführen.
    public static let onlineStandard = TimeControl(minutes: 10, increment: 5)
}
