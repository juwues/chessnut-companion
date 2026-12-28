import ChessComKit
import ChessDomain
import Foundation
import LichessKit

/// Wo eine Online-Partie gespielt wurde.
public enum ChessPlatform: String, Codable, CaseIterable, Identifiable, Sendable {
    case lichess, chessCom
    public var id: Self { self }
}

/// Woran die App eine Partie bei einer Schachplattform wiedererkennt und was sie über den Gegner weiß.
public struct OnlineGame: Codable, Hashable, Sendable {
    public var id: String
    public var opponentName: String
    /// Gäste ohne Konto lassen sich nicht noch einmal herausfordern.
    public var isGuest: Bool
    public var opponentRating: Int?
    public var isRated: Bool
    /// Direkt herausgefordert statt über die Suche gefunden.
    public var isFriend: Bool
    /// Fehlt bei Partien von Lichess, auch bei allen aus der Zeit, als es nur Lichess gab.
    private var site: ChessPlatform?
    public var platform: ChessPlatform { site ?? .lichess }

    public init(id: String, opponentName: String, isGuest: Bool = false, opponentRating: Int? = nil, isRated: Bool = false, isFriend: Bool = false,
                platform: ChessPlatform = .lichess) {
        self.id = id
        site = platform == .lichess ? nil : platform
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

    public var url: URL? {
        switch platform {
        case .lichess: URL(string: "https://lichess.org/\(id)")
        case .chessCom: URL(string: "https://www.chess.com/game/\(id)")
        }
    }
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
        clock = GameClock(initial: archived.clockInitial, increment: archived.clockIncrement, left: archived.clocks.map { .milliseconds($0 * 10) })
    }

    /// Beendete Partie von Chess.com. `user`: Name des Kontos, aus dessen Sicht sie erzählt wird.
    /// `nil`, wenn er nicht mitgespielt hat oder die App solche Partien nicht kennt.
    public init?(_ archived: ChessComGame, user: String) {
        let name = user.lowercased(), side = archived.white.username.lowercased() == name ? Side.white : .black
        let (own, other) = side == .white ? (archived.white, archived.black) : (archived.black, archived.white)
        guard archived.isUsable, own.username.lowercased() == name, let game = try? ChessGame(refereed: archived.moves) else { return nil }
        self.init(online: OnlineGame(id: archived.id, opponentName: other.username, opponentRating: other.rating, isRated: archived.isRated, platform: .chessCom),
                  playerSide: side)
        startedAt = archived.startedAt
        lastMoveAt = archived.endedAt
        moves = game.moves.map(\.move)
        outcome = archived.outcome
        clock = GameClock(initial: archived.clockInitial, increment: archived.clockIncrement, left: archived.clocks)
    }
}

extension GameClock {
    /// Endstand der Uhren. `left`: Restzeit nach jedem Halbzug. `nil`, wenn die App diese Bedenkzeit nicht darstellen kann.
    init?(initial: Int?, increment: Int, left: [Duration]) {
        guard let initial, initial > 0, initial % 60 == 0, left.count > 1 else { return nil }
        // Weiß steht an den geraden Stellen.
        let last = left.count - 1, (white, black) = last % 2 == 0 ? (last, last - 1) : (last - 1, last)
        self.init(control: TimeControl(minutes: initial / 60, increment: increment), whiteLeft: left[white], blackLeft: left[black])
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
