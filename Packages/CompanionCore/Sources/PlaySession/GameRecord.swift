import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation

extension OpponentConfig {
    /// Name für PGN und Lichess. In der App steht `title`, die Engine nur in den Details.
    public var displayName: String {
        switch self {
        case .stockfish(let elo?): "Stockfish \(elo)"
        case .stockfish(nil): "Stockfish"
        case .maia(_, let elo): "Maia \(elo)"
        }
    }

    /// Richtwert, um Erklärungen auf das Niveau des Nutzers zuzuschneiden.
    public var referenceElo: Int {
        switch self {
        case .stockfish(let elo): min(elo ?? 2600, 2600)
        case .maia(_, let elo): elo
        }
    }
}

/// Mitten in der Partie hat jemand anderes eine Seite übernommen.
public struct Handover: Codable, Hashable, Sendable {
    /// Gespielte Halbzüge zu diesem Zeitpunkt.
    public var ply: Int
    public var side: Side
    /// Wer die Seite bis dahin gespielt hat, `nil` für einen Menschen.
    public var previous: OpponentConfig?
    /// `GameRecord.playerSide` vor der Übergabe.
    public var playerSide: Side
}

/// Die Partie wurde ohne App gespielt und aus dem Speicher des Bretts geholt.
public struct BoardOrigin: Codable, Hashable, Sendable {
    /// Wann gespielt wurde, weiß das Brett nicht.
    public var importedAt: Date
    /// Die Partie ging weiter, aber ab hier passt kein legaler Zug mehr zu den Stellungen.
    public var isCutShort: Bool
}

/// Namen zweier Menschen am selben Brett. Beide sind freiwillig.
public struct PlayerNames: Codable, Hashable, Sendable {
    public private(set) var white: String?
    public private(set) var black: String?

    /// `nil`, wenn kein Name übrig bleibt. Überlange werden gekürzt, sie stehen auch in der Kopfleiste und in Listen.
    public init?(white: String, black: String) {
        self.white = Self.tidy(white)
        self.black = Self.tidy(black)
        if self.white == nil, self.black == nil { return nil }
    }

    public static let maxLength = 20

    /// `nil` für einen leeren Namen.
    public static func tidy(_ name: String) -> String? {
        let short = name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength).trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? nil : short
    }

    public subscript(side: Side) -> String? { side == .white ? white : black }

    /// Für die Revanche mit getauschten Farben.
    public var swapped: PlayerNames {
        var names = self
        (names.white, names.black) = (black, white)
        return names
    }
}

/// Wozu der Coach in einer Partie mit Höchstzahl schon etwas gesagt hat. Je Stellung zählt es einmal, noch einmal nachsehen kostet nichts.
struct HelpUse: Codable, Hashable {
    enum Kind: String, Codable { case hint, message }

    var kind: Kind
    /// Wem er geholfen hat. Zu zweit zählt jeder für sich.
    var side: Side
    var fen: String
}

/// Gespeicherte Partie, laufend oder beendet.
public struct GameRecord: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    /// Zeitpunkt des letzten Zugs. Fehlt bei Partien aus älteren Fassungen.
    public var lastMoveAt: Date?
    /// Wer gegen `playerSide` spielt. `nil`: ebenfalls ein Mensch, am selben Brett, am zweiten iPhone oder online.
    public private(set) var opponent: OpponentConfig?
    /// Aus dieser Sicht erzählt die App die Partie. Hier sitzt immer ein Mensch.
    public private(set) var playerSide: Side
    /// Fehlt, wenn niemand Namen eingetragen hat.
    public private(set) var names: PlayerNames?
    /// Fehlt bei Partien ohne Übergabe.
    public private(set) var handovers: [Handover]?
    public var startFEN: String
    public var moves: [ChessMove]
    public var outcome: GameOutcome?
    /// Fehlt bei Partien aus älteren Fassungen und aus dem Brettspeicher.
    public var clock: GameClock?
    public var review: GameReview?
    public var report: CoachReport?
    /// Besprechung des Sprachmodells aus Sicht der anderen Seite. Gibt es nur, wenn dort auch ein Mensch saß.
    public var opponentReport: CoachReport?
    public var lichessURL: URL?
    /// Wo die Partie im Netz zu sehen ist.
    public var webPage: (platform: ChessPlatform, url: URL)? {
        if let lichessURL { return (.lichess, lichessURL) }
        return online?.url.map { (online?.platform ?? .lichess, $0) }
    }
    /// Fehlt bei Partien, die mit der App gespielt wurden.
    public private(set) var origin: BoardOrigin?
    /// `true`, wenn die Startstellung vom Brett kam. Fehlt sonst.
    private var setUpOnBoard: Bool?
    /// Fehlt bei Partien, die nicht über eine Schachplattform gespielt werden.
    public private(set) var online: OnlineGame?
    /// Fehlt bei Partien, die nicht an zwei iPhones gespielt werden.
    public internal(set) var nearby: NearbyGame?
    /// So viele Tipps und ebenso viele Meldungen des Live-Coachs gibt es für jeden höchstens. Zu zweit vor der Partie gewählt.
    public private(set) var helpLimit: Int?
    /// Fehlt, solange nichts zu zählen war.
    var helpUse: Set<HelpUse>?

    public init(id: UUID = UUID(), startedAt: Date = Date(), opponent: OpponentConfig?, playerSide: Side, names: PlayerNames? = nil,
                startFEN: String = ChessGame.standardFEN, moves: [ChessMove] = [], outcome: GameOutcome? = nil,
                timeControl: TimeControl? = nil, helpLimit: Int? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.opponent = opponent
        self.playerSide = playerSide
        self.names = names
        self.startFEN = startFEN
        self.moves = moves
        self.outcome = outcome
        clock = GameClock(control: timeControl)
        self.helpLimit = helpLimit
    }

    /// Spielt aus einer Stellung der Auswertung gegen den Computer weiter. Eine eigene Partie: Die Züge davor gehören der alten.
    public init(continuing position: ChessGame, as side: Side, against opponent: OpponentConfig) {
        self.init(opponent: opponent, playerSide: side, startFEN: position.fen)
    }

    /// Beginnt mit den Figuren, die schon auf dem Brett standen. Was davor geschah, weiß niemand.
    public init(fromBoard position: ChessGame, opponent: OpponentConfig?, playerSide: Side, names: PlayerNames? = nil, timeControl: TimeControl? = nil,
                helpLimit: Int? = nil) {
        self.init(opponent: opponent, playerSide: playerSide, names: names, startFEN: position.fen, timeControl: timeControl, helpLimit: helpLimit)
        setUpOnBoard = startsFromPosition ? true : nil
    }

    /// Noch einmal ab derselben Startstellung, mit denselben Spielern und Farben.
    public init(repeating record: GameRecord) {
        self.init(opponent: record.opponent, playerSide: record.playerSide, names: record.names, startFEN: record.startFEN,
                  timeControl: record.clock?.control, helpLimit: record.helpLimit)
        setUpOnBoard = record.setUpOnBoard
    }

    /// Begann mit der App, aber nicht in der Grundstellung.
    public var startsFromPosition: Bool { startFEN != ChessGame.standardFEN && !isImported }
    public var isFromBoard: Bool { setUpOnBoard == true }

    /// Zugnummer, mit der die Partie begann, wenn sie aus einer Auswertung weitergespielt wurde.
    public var continuedFrom: Int? {
        guard startsFromPosition, !isFromBoard else { return nil }
        return startFEN.split(separator: " ").last.flatMap { Int($0) }
    }

    /// Partie gegen einen Menschen über eine Schachplattform.
    public init(online: OnlineGame, playerSide: Side) {
        self.init(opponent: nil, playerSide: playerSide)
        self.online = online
        // Liegt schon dort und muss nicht mehr abgelegt werden.
        if online.platform == .lichess { lichessURL = online.url }
    }

    /// Partie an zwei iPhones, aus Sicht dessen, der dieses hier hält.
    public init(nearby: NearbyGame, startFEN: String = ChessGame.standardFEN) {
        self.init(opponent: nil, playerSide: nearby.side, startFEN: startFEN, helpLimit: nearby.invitation.helpLimit)
        self.nearby = nearby
    }

    /// Die Partie liegt jetzt woanders. An diesem iPhone spielen vielleicht beide, dann braucht jeder seinen Namen.
    mutating func move(to nearby: NearbyGame, ownName: String?) {
        self.nearby = nearby
        // Nach `share` bleibt vielleicht die andere Seite hier.
        playerSide = nearby.side
        guard nearby.place == .here else { return }
        let own = ownName ?? names?[playerSide] ?? "", partner = nearby.partnerName ?? names?[playerSide.opposite] ?? ""
        names = playerSide == .white ? PlayerNames(white: own, black: partner) : PlayerNames(white: partner, black: own)
    }

    /// Eine Partie, die an diesem iPhone begonnen hat, soll sich auf zwei verteilen. Mit Bedenkzeit geht das nicht, dort misst jedes für sich.
    public var canBeShared: Bool { isTwoPlayer && nearby == nil && !isFinished && clock?.control == nil }

    /// Lädt das zweite iPhone dazu ein. `side`: wer hier bleibt, sobald es da ist. Wer an einem Gerät helfen lassen durfte, darf es auch danach.
    public mutating func share(as side: Side) {
        guard canBeShared else { return }
        nearby = NearbyGame(inviting: NearbyInvitation(hostSide: side, help: .both, helpLimit: helpLimit), partnerName: names?[side.opposite])
    }

    /// Der Stand, gegen den sich zwei iPhones entschieden haben, als eigene Partie an diesem.
    public init(discarded game: ChessGame, of record: GameRecord, ownName: String?) {
        var kept = record
        if let nearby = record.nearby {
            // Nur wegen der Namen, gespielt wird sie ohne das andere iPhone.
            kept.move(to: NearbyGame(invitation: nearby.invitation, isHost: nearby.isHost, partnerName: nearby.partnerName, takebacks: 0,
                                     seat: NearbySeat(place: nearby.isHost ? .host : .guest, moves: 1)), ownName: ownName)
        }
        self.init(startedAt: record.startedAt, opponent: nil, playerSide: record.playerSide, names: kept.names, startFEN: game.startFEN,
                  moves: game.moves.map(\.move), outcome: game.outcome, helpLimit: record.helpLimit)
        // In der Liste steht sie hinter der Partie, in der es weitergeht.
        lastMoveAt = record.lastPlayedAt.addingTimeInterval(-1)
    }

    /// Zwei Menschen haben ohne App gespielt. Steht am Ende kein Matt oder Patt, bleibt das Ergebnis offen.
    public init(_ recorded: RecordedGame, importedAt: Date) {
        self.init(startedAt: importedAt, opponent: nil, playerSide: .white, startFEN: recorded.startFEN, moves: recorded.moves)
        origin = BoardOrigin(importedAt: importedAt, isCutShort: recorded.isCutShort)
        // Das Brett misst keine Zeit.
        clock = nil
        outcome = (try? game())?.outcome
    }

    public var isImported: Bool { origin != nil }
    /// Aus dem Brettspeicher kommt nur, was zu Ende gespielt ist, auch wenn das Ergebnis fehlt.
    public var isFinished: Bool { outcome != nil || isImported }
    /// Angefangen, aber nicht zu Ende gespielt.
    public var isInterrupted: Bool { !isFinished && (!moves.isEmpty || mode.isRemote) }
    public var lastPlayedAt: Date { lastMoveAt ?? startedAt }

    /// Zwei Menschen am selben Brett.
    public var isTwoPlayer: Bool { opponent == nil && online == nil && (nearby == nil || nearby?.place == .here) }
    public func isHuman(_ side: Side) -> Bool { side == playerSide || isTwoPlayer }
    /// Diese Seite zieht an diesem Gerät.
    func isPlayedHere(_ side: Side) -> Bool { isHuman(side) && mode != .watching }

    /// Name des Menschen am anderen Gerät, soweit bekannt.
    public var remoteName: String? { online?.opponentName ?? (nearby?.place == .here ? nil : nearby?.partnerName) }

    /// Zu zweit schauen beide auf denselben Bildschirm, „Du“ wäre dort nicht eindeutig.
    public func name(of side: Side) -> String {
        if isTwoPlayer { return names?[side] ?? (side == .white ? "Weiß" : "Schwarz") }
        return side == playerSide ? "Du" : remoteName ?? "Gegner"
    }

    /// Richtwert für Erklärungen. Wie stark ein Mensch am selben Brett spielt, weiß die App nicht.
    public var referenceElo: Int { online?.opponentRating ?? (opponent ?? handovers?.last { $0.previous != nil }?.previous)?.referenceElo ?? 1500 }

    /// Besprechung des Sprachmodells aus Sicht einer Seite.
    subscript(reportFor side: Side) -> CoachReport? {
        get { side == playerSide ? report : opponentReport }
        set { if side == playerSide { report = newValue } else { opponentReport = newValue } }
    }

    public func game() throws -> ChessGame {
        var game = try ChessGame(startFEN: startFEN, moves: moves, isRefereed: online != nil)
        game.restore(outcome: outcome)
        return game
    }

    public func pgn(playerName: String) throws -> String {
        let date = startedAt.formatted(.iso8601.year().month().day().dateSeparator(.dash)).replacingOccurrences(of: "-", with: ".")
        if isImported {
            // Weder Tag noch Spieler sind bekannt.
            return try PGN.write(game(), tags: [
                ("Event", "Partie am Brett"), ("Site", "Chessnut Go"), ("Date", "????.??.??"), ("Round", "-"), ("White", "Weiß"), ("Black", "Schwarz"),
            ])
        }
        var tags = [
            ("Event", "Übungspartie"), ("Site", "Chessnut Go"), ("Date", date), ("Round", "-"),
            ("White", players(of: .white, playerName)), ("Black", players(of: .black, playerName)),
        ]
        if let control = clock?.control { tags.append(("TimeControl", control.pgn)) }
        if [.win(.white, .timeout), .win(.black, .timeout), .draw(.timeout)].contains(outcome) { tags.append(("Termination", "time forfeit")) }
        return try PGN.write(game(), tags: tags)
    }

    // MARK: - Übergabe

    /// Ein Mensch spielt für den Computer weiter.
    mutating func letHumanTakeOver() {
        guard opponent != nil else { return }
        note(playerSide.opposite)
        opponent = nil
        tidyHandovers()
    }

    /// Der Computer spielt für einen von zwei Menschen weiter. Erzählt wird danach aus Sicht dessen, der bleibt.
    mutating func letComputerTakeOver(_ side: Side, as computer: OpponentConfig) {
        guard isTwoPlayer else { return }
        note(side)
        opponent = computer
        // Damit ist es nicht mehr die gemeinsame Partie.
        nearby = nil
        playerSide = side.opposite
        tidyHandovers()
    }

    private mutating func note(_ side: Side) {
        handovers = (handovers ?? []) + [Handover(ply: moves.count, side: side, previous: isHuman(side) ? nil : opponent, playerSide: playerSide)]
    }

    /// Lässt nur Übergaben stehen, zwischen denen auch gezogen wurde. Nach dem Zurücknehmen kann eine hinter dem letzten Zug liegen.
    mutating func tidyHandovers() {
        var kept: [Handover] = []
        for var handover in handovers ?? [] {
            handover.ply = min(handover.ply, moves.count)
            // Wer keinen Zug gemacht hat, taucht nicht auf.
            let isBrief = kept.contains { $0.side == handover.side && $0.ply == handover.ply }
            if handover.ply > 0, !isBrief { kept.append(handover) }
        }
        for index in kept.indices.reversed() {
            let side = kept[index].side
            let next = kept[(index + 1)...].first { $0.side == side }.map(\.previous) ?? (isHuman(side) ? nil : opponent)
            if next == kept[index].previous { kept.remove(at: index) }
        }
        handovers = kept.isEmpty ? nil : kept
    }

    /// Alle, die eine Seite gespielt haben, in ihrer Reihenfolge.
    private func players(of side: Side, _ playerName: String) -> String {
        let owner = handovers?.first?.playerSide ?? playerSide
        let holders = (handovers ?? []).filter { $0.side == side }.map(\.previous) + [isHuman(side) ? nil : opponent]
        return holders.map { $0?.displayName ?? (side == owner ? playerName : remoteName ?? names?[side] ?? "Mitspieler") }.joined(separator: ", ")
    }
}

extension Collection<GameRecord> {
    /// Alles, was in der Partieliste steht, zuletzt gespielte zuerst.
    public var played: [GameRecord] {
        filter { $0.isFinished || $0.isInterrupted }.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    /// Beendete Partien, denen noch die Auswertung fehlt, neueste zuerst. Weiter zurück blättert kaum jemand, und jede kostet Akku.
    public var awaitingReview: [GameRecord] { played.prefix(50).filter { $0.isFinished && $0.review == nil && !$0.moves.isEmpty } }

    /// Lädt zum Weiterspielen ein, solange danach keine andere Partie gespielt wurde.
    public var current: GameRecord? { played.first.flatMap { $0.isInterrupted ? $0 : nil } }

    /// „Im Wechsel“: die andere Farbe als in der letzten Partie gegen den Computer, zum Einstieg Weiß.
    /// Ab einer Stellung gespielt zählt nicht, dort hängt die Farbe an der Stellung.
    public var nextSideAgainstComputer: Side { played.first { $0.opponent != nil && !$0.startsFromPosition }?.playerSide.opposite ?? .white }

    /// Ob diese Figuren auf dem Brett eine eigene Stellung sind, mit der eine neue Partie beginnen könnte. Die Reste der letzten Partie
    /// sind keine, auch wenn deren letzte zwei Züge am Brett niemand mehr ausgeführt hat.
    public func offersStart(from placement: Placement) -> Bool {
        guard placement != .start else { return false }
        do throws(PlacementProblem) { _ = try placement.startableGames() } catch {
            switch error {
            // Mitten im Aufbauen oder nach dem Matt gibt es nichts zu beginnen.
            case .missingKing, .extraKing, .over: return false
            // Was hier noch nicht stimmt, lässt sich am Brett ändern.
            case .pawnOnEdge, .tooManyPieces, .bothInCheck: break
            }
        }
        guard let last = played.first, var game = try? last.game() else { return true }
        for _ in 0..<2 where game.placement != placement && !game.moves.isEmpty { game.undo() }
        return game.placement != placement
    }

    /// Ohne Zug, etwa weil alle zurückgenommen sind. Daran gibt es nichts fortzusetzen, sobald eine andere Partie beginnt.
    public var unplayed: [GameRecord] { filter { !$0.isFinished && $0.moves.isEmpty && $0.online == nil } }

    /// Lichess-Namen der Freunde, zuletzt herausgeforderte zuerst.
    public var friends: [String] {
        var seen: Set<String> = []
        return played.compactMap(\.online).filter { $0.isFriend && !$0.isGuest && seen.insert($0.opponentName).inserted }.map(\.opponentName)
    }
}
