import ChessDomain
import Foundation

// Antworten der Board API von Lichess, auf das gekürzt, was die App braucht. Unbekanntes wird überlesen.

public struct LichessPlayer: Hashable, Sendable {
    /// Fehlt bei Spielern ohne Konto.
    public var id: String?
    public var name: String
    public var rating: Int?
    public init(id: String?, name: String, rating: Int? = nil) {
        self.id = id
        self.name = name
        self.rating = rating
    }
}

extension LichessPlayer: Decodable {
    private enum CodingKeys: String, CodingKey { case id, name, username, rating }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        // Je nach Endpunkt heißt das Feld anders, bei Gästen fehlt es.
        let name = try container.decodeIfPresent(String.self, forKey: .name) ?? container.decodeIfPresent(String.self, forKey: .username)
        self.name = if let name, id != nil || name != "Anonymous" { name } else { "Gast" }
        rating = try container.decodeIfPresent(Int.self, forKey: .rating)
    }
}

private struct Variant: Decodable { var key: String }
private struct Compatibility: Decodable { var board: Bool? }

/// Eine laufende Partie, wie sie im Ereignisstrom und in der Liste der laufenden Partien steht.
public struct LichessGameStart: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var side: Side
    public var opponent: LichessPlayer
    public var isRated: Bool
    /// Direkt herausgefordert statt über die Suche gefunden.
    public var isFriend: Bool
    /// Nur Standardschach mit Uhr ab Blitz lässt sich über die Schnittstelle spielen.
    public var isPlayable: Bool

    private enum CodingKeys: String, CodingKey { case gameId, color, opponent, rated, source, speed, variant, compat }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .gameId)
        side = try container.decode(Side.self, forKey: .color)
        opponent = try container.decode(LichessPlayer.self, forKey: .opponent)
        isRated = try container.decodeIfPresent(Bool.self, forKey: .rated) ?? false
        isFriend = try container.decodeIfPresent(String.self, forKey: .source) == "friend"
        let speed = try container.decodeIfPresent(String.self, forKey: .speed) ?? ""
        let variant = try container.decodeIfPresent(Variant.self, forKey: .variant)?.key ?? "standard"
        let isAllowed = try container.decodeIfPresent(Compatibility.self, forKey: .compat)?.board ?? true
        isPlayable = isAllowed && variant == "standard" && ["blitz", "rapid", "classical"].contains(speed)
    }
}

/// Jemand fordert dich heraus oder du jemanden.
public struct LichessChallenge: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var challenger: LichessPlayer?
    public var isRated: Bool
    /// Sekunden. `nil` ohne Uhr, also bei Fernschach.
    public var clockLimit: Int?
    public var clockIncrement: Int
    /// Farbe des Herausforderers, `nil`, wenn gelost wird.
    public var challengerSide: Side?
    /// Die Partie, zu der jemand eine Revanche möchte. Lichess meldet sie wie eine Herausforderung.
    public var rematchOf: String?
    public var isPlayable: Bool

    private struct Clock: Decodable { var limit: Int?; var increment: Int? }
    private enum CodingKeys: String, CodingKey { case id, challenger, rated, timeControl, color, speed, variant, rematchOf }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        challenger = try container.decodeIfPresent(LichessPlayer.self, forKey: .challenger)
        isRated = try container.decodeIfPresent(Bool.self, forKey: .rated) ?? false
        let clock = try container.decodeIfPresent(Clock.self, forKey: .timeControl)
        clockLimit = clock?.limit
        clockIncrement = clock?.increment ?? 0
        challengerSide = try container.decodeIfPresent(String.self, forKey: .color).flatMap(Side.init(rawValue:))
        rematchOf = try container.decodeIfPresent(String.self, forKey: .rematchOf)
        let speed = try container.decodeIfPresent(String.self, forKey: .speed) ?? ""
        let variant = try container.decodeIfPresent(Variant.self, forKey: .variant)?.key ?? "standard"
        isPlayable = variant == "standard" && ["blitz", "rapid", "classical"].contains(speed)
    }
}

public enum LichessEvent: Hashable, Sendable {
    case gameStart(LichessGameStart)
    case gameFinish(id: String)
    case challenge(LichessChallenge)
    case challengeCanceled(id: String)
    /// `reason`: Schlüssel von Lichess, etwa „later“ oder „tooFast“.
    case challengeDeclined(id: String, reason: String?)
}

extension LichessEvent: Decodable {
    private enum CodingKeys: String, CodingKey { case type, game, challenge }
    private struct Finished: Decodable { var gameId: String }
    private struct Reference: Decodable { var id: String; var declineReasonKey: String? }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "gameStart": self = .gameStart(try container.decode(LichessGameStart.self, forKey: .game))
        case "gameFinish": self = .gameFinish(id: try container.decode(Finished.self, forKey: .game).gameId)
        case "challenge": self = .challenge(try container.decode(LichessChallenge.self, forKey: .challenge))
        case "challengeCanceled": self = .challengeCanceled(id: try container.decode(Reference.self, forKey: .challenge).id)
        case "challengeDeclined":
            let declined = try container.decode(Reference.self, forKey: .challenge)
            self = .challengeDeclined(id: declined.id, reason: declined.declineReasonKey)
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unbekanntes Ereignis: \(other)")
        }
    }
}

/// Was aus einer eigenen Herausforderung wird.
public enum LichessChallengeUpdate: Hashable, Sendable, Decodable {
    case created(id: String)
    case accepted, declined, canceled

    private enum CodingKeys: String, CodingKey { case id, challenge, done }
    private struct Reference: Decodable { var id: String }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decodeIfPresent(String.self, forKey: .done) {
        case "accepted": self = .accepted
        case "declined": self = .declined
        case .some: self = .canceled
        case nil:
            // Früher war die Herausforderung noch einmal verpackt.
            let id = try container.decodeIfPresent(String.self, forKey: .id) ?? container.decode(Reference.self, forKey: .challenge).id
            self = .created(id: id)
        }
    }
}

/// Veränderlicher Teil einer Partie.
public struct LichessGameState: Decodable, Hashable, Sendable {
    public var moves: [ChessMove]
    /// Restzeit in Millisekunden.
    public var whiteTime: Int
    public var blackTime: Int
    public var status: String
    public var winner: Side?
    /// Wer gerade Remis anbietet.
    public var drawOffers: Set<Side>
    /// Wer darum bittet, den letzten Zug zurückzunehmen.
    public var takebackOffers: Set<Side>

    private enum CodingKeys: String, CodingKey { case moves, wtime, btime, status, winner, wdraw, bdraw, wtakeback, btakeback }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        moves = try container.decode(String.self, forKey: .moves).split(separator: " ").map { text in
            guard let move = ChessMove(uci: String(text)) else {
                throw DecodingError.dataCorruptedError(forKey: .moves, in: container, debugDescription: "Kein UCI-Zug: \(text)")
            }
            return move
        }
        whiteTime = try container.decodeIfPresent(Int.self, forKey: .wtime) ?? 0
        blackTime = try container.decodeIfPresent(Int.self, forKey: .btime) ?? 0
        status = try container.decode(String.self, forKey: .status)
        winner = try container.decodeIfPresent(Side.self, forKey: .winner)
        func sides(_ white: CodingKeys, _ black: CodingKeys) throws -> Set<Side> {
            var sides: Set<Side> = []
            if try container.decodeIfPresent(Bool.self, forKey: white) == true { sides.insert(.white) }
            if try container.decodeIfPresent(Bool.self, forKey: black) == true { sides.insert(.black) }
            return sides
        }
        drawOffers = try sides(.wdraw, .bdraw)
        takebackOffers = try sides(.wtakeback, .btakeback)
    }

    private var ending: LichessEnding { LichessEnding(status: status, winner: winner) }
    public var isRunning: Bool { ending.isRunning }
    public var isAborted: Bool { ending.isAborted }
    /// Ergebnis der Partie. `game` ist die Endstellung. `nil`, solange sie läuft oder wenn sie abgebrochen wurde.
    public func outcome(of game: ChessGame) -> GameOutcome? { ending.outcome(of: game) }
}

/// Wie eine Partie bei Lichess ausging.
struct LichessEnding {
    var status: String
    var winner: Side?

    var isRunning: Bool { status == "created" || status == "started" }
    /// Beendet, bevor beide gezogen haben. Solche Partien zählen nicht.
    var isAborted: Bool { status == "aborted" || (status == "noStart" && winner == nil) }

    /// `game` ist die Endstellung, denn Lichess nennt den Grund für ein Remis nicht.
    func outcome(of game: ChessGame) -> GameOutcome? {
        guard !isRunning, !isAborted else { return nil }
        guard let winner else {
            return switch status {
            case "stalemate": .draw(.stalemate)
            case "outoftime": .draw(.timeout)
            default: .draw(game.drawReason ?? .agreement)
            }
        }
        return switch status {
        case "mate": .win(winner, .checkmate)
        case "resign": .win(winner, .resignation)
        case "outoftime": .win(winner, .timeout)
        case "timeout", "noStart": .win(winner, .abandoned)
        default: .win(winner, .unknown)
        }
    }
}

public struct LichessGameFull: Decodable, Hashable, Sendable {
    public var id: String
    /// Millisekunden. `nil` ohne Uhr.
    public var clockInitial: Int?
    public var clockIncrement: Int
    public var state: LichessGameState

    private struct Clock: Decodable { var initial: Int?; var increment: Int? }
    private enum CodingKeys: String, CodingKey { case id, clock, state }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        let clock = try container.decodeIfPresent(Clock.self, forKey: .clock)
        clockInitial = clock?.initial
        clockIncrement = clock?.increment ?? 0
        state = try container.decode(LichessGameState.self, forKey: .state)
    }
}

public enum LichessGameUpdate: Hashable, Sendable, Decodable {
    case full(LichessGameFull)
    case state(LichessGameState)
    /// `claimWinIn`: Sekunden, bis man den Sieg beanspruchen darf.
    case opponentGone(Bool, claimWinIn: Int?)

    private enum CodingKeys: String, CodingKey { case type, gone, claimWinInSeconds }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "gameFull": self = .full(try LichessGameFull(from: decoder))
        case "gameState": self = .state(try LichessGameState(from: decoder))
        case "opponentGone":
            self = .opponentGone(try container.decode(Bool.self, forKey: .gone), claimWinIn: try container.decodeIfPresent(Int.self, forKey: .claimWinInSeconds))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unbekannte Meldung: \(other)")
        }
    }
}

/// Eine beendete Partie aus der Liste eines Kontos.
public struct LichessArchivedGame: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var white: LichessPlayer
    public var black: LichessPlayer
    public var startedAt: Date
    public var lastMoveAt: Date
    public var isRated: Bool
    /// Direkt herausgefordert statt über die Suche gefunden.
    public var isFriend: Bool
    /// Standardschach aus der Grundstellung, mit Zügen und nicht abgebrochen.
    public var isUsable: Bool
    /// In englischer Kurzschreibweise.
    public var moves: [String]
    /// Sekunden. `nil` ohne Uhr.
    public var clockInitial: Int?
    public var clockIncrement: Int
    /// Restzeit nach jedem Halbzug in Hundertstelsekunden.
    public var clocks: [Int]
    private var status: String
    private var winner: Side?

    private struct Clock: Decodable { var initial: Int?; var increment: Int? }
    private struct Players: Decodable { var white: Seat; var black: Seat }
    private struct Seat: Decodable {
        var user: LichessPlayer?
        var rating: Int?
        var aiLevel: Int?

        var player: LichessPlayer {
            if let user { return LichessPlayer(id: user.id, name: user.name, rating: rating) }
            return LichessPlayer(id: nil, name: aiLevel.map { "Stockfish, Stufe \($0)" } ?? "Gast")
        }
    }
    private enum CodingKeys: String, CodingKey {
        case id, players, createdAt, lastMoveAt, rated, source, variant, initialFen, moves, clock, clocks, status, winner
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func date(_ key: CodingKeys) throws -> Date { Date(timeIntervalSince1970: try container.decode(Double.self, forKey: key) / 1000) }
        id = try container.decode(String.self, forKey: .id)
        let players = try container.decode(Players.self, forKey: .players)
        white = players.white.player
        black = players.black.player
        startedAt = try date(.createdAt)
        lastMoveAt = try date(.lastMoveAt)
        isRated = try container.decodeIfPresent(Bool.self, forKey: .rated) ?? false
        isFriend = try container.decodeIfPresent(String.self, forKey: .source) == "friend"
        moves = try container.decodeIfPresent(String.self, forKey: .moves)?.split(separator: " ").map(String.init) ?? []
        let clock = try container.decodeIfPresent(Clock.self, forKey: .clock)
        clockInitial = clock?.initial
        clockIncrement = clock?.increment ?? 0
        clocks = try container.decodeIfPresent([Int].self, forKey: .clocks) ?? []
        status = try container.decode(String.self, forKey: .status)
        winner = try container.decodeIfPresent(Side.self, forKey: .winner)
        let isStandard = try container.decode(String.self, forKey: .variant) == "standard" && !container.contains(.initialFen)
        let ending = LichessEnding(status: status, winner: winner)
        isUsable = isStandard && !moves.isEmpty && !ending.isRunning && !ending.isAborted
    }

    /// `game` ist die Endstellung.
    public func outcome(of game: ChessGame) -> GameOutcome? { LichessEnding(status: status, winner: winner).outcome(of: game) }
}

/// Offene Herausforderung mit einem Link, den jeder annehmen kann.
public struct LichessInvitation: Decodable, Hashable, Sendable {
    public var id: String
    public var url: URL
}
