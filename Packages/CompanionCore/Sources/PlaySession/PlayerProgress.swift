import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import Observation

/// Was eine einzelne Partie zum Verlauf beiträgt. Wird nicht gespeichert, damit bessere Regeln auch für alte Partien gelten.
public struct GameInsight: Hashable, Sendable {
    /// Fehlt ohne Auswertung und wenn kein einzelner Zug die Partie entschied.
    public var moment: DecisiveMoment?
    public var opening: Opening?
    /// Fehler des Spielers. Leer ohne Auswertung.
    public var slips: [Slip] = []

    init(moment: DecisiveMoment? = nil, opening: Opening? = nil, slips: [Slip] = []) {
        self.moment = moment; self.opening = opening; self.slips = slips
    }

    /// Spielt Varianten nach und gehört deshalb nicht auf den Hauptthread.
    init(_ record: GameRecord) {
        guard let game = try? record.game() else { return }
        opening = OpeningBook.opening(of: game)
        guard let review = record.review else { return }
        moment = LocalCoach.decisiveMoment(of: game, review: review)
        slips = LocalCoach.slips(of: record.playerSide, in: review, game: game)
    }
}

/// Wie der Spieler zuletzt gespielt hat, zum Vergleich mit einer Partie. Werte je Partie gemittelt.
public struct UsualPlay: Hashable, Sendable {
    public var games: Int
    /// 0...100
    public var accuracy: Double
    /// 0...100
    public var bestMoveShare: Double
    public var errors: Double
}

/// Vorsatz, der vor der Partie galt, und was daraus wurde.
public struct ResolutionBalance: Hashable, Sendable {
    public var resolution: Resolution
    /// Passende Fehler je Partie, die besprochene zuletzt.
    public var counts: [Int]
    /// Kein einziger passender Fehler in der besprochenen Partie.
    public var isKept: Bool { counts.last == 0 }
    public var text: String { resolution.tally(counts.last ?? 0, before: Array(counts.dropLast())) }
}

/// Vorschlag nach mehreren gleichen Ergebnissen gegen dieselbe Stärke. Die App ändert nichts von selbst.
public struct StrengthAdvice: Hashable, Sendable {
    public var isStronger: Bool
    public var streak: Int
    public var choice: OpponentChoice

    public var text: String {
        let ordinals = [3: "dritte", 6: "sechste", 9: "neunte"]
        let ordinal = ordinals[streak]
        return isStronger
            ? "Das war dein \(ordinal.map { $0 + "r" } ?? "\(streak).") Sieg in Folge. Magst du es beim nächsten Mal etwas schwerer?"
            : "Das war deine \(ordinal ?? "\(streak).") Niederlage in Folge. Magst du es beim nächsten Mal etwas leichter?"
    }
}

/// Wie stark der Nutzer sich selbst einschätzt, und seit wann.
public struct StatedStrength: Codable, Hashable, Sendable {
    public var elo: Int
    public var since: Date

    public init(elo: Int, since: Date = Date()) { self.elo = elo; self.since = since }
}

/// Geschätzte Spielstärke, auf der Skala der Gegner. Keine offizielle Wertung.
public struct PlayerStrength: Hashable, Sendable {
    public var elo: Int
    /// So viele Partien stecken darin.
    public var games: Int
    /// Ausgangspunkt ist, was der Nutzer angegeben hat.
    public var isStated: Bool

    public init(elo: Int, games: Int, isStated: Bool) { self.elo = elo; self.games = games; self.isStated = isStated }
}

extension GameRecord {
    /// Kurze Partien sagen über das eigene Spiel nichts, außer sie endeten matt.
    private static let shortest = 10

    /// Ob die Partie zeigt, wie der Spieler spielt. Zu zweit ist nicht bekannt, wer an welcher Seite saß.
    public var countsForProgress: Bool {
        guard !isTwoPlayer, handovers == nil, startFEN == ChessGame.standardFEN, let outcome else { return false }
        let own = playerSide == .white ? (moves.count + 1) / 2 : moves.count / 2
        if case .win(_, .checkmate) = outcome { return true }
        return own >= Self.shortest
    }
}

/// Auswertung über mehrere Partien. Zu einer Partie zählt nur, was davor gespielt wurde: So bleibt stehen, was die App einmal gesagt hat.
@MainActor @Observable
public final class PlayerProgress {
    private static let averaged = 10
    private static let window = 5
    /// Ältere Ergebnisse sagen wenig darüber, wie stark man heute spielt.
    private static let rated = 20
    /// Weniger Partien ergeben kein Muster.
    private static let minimum = 3

    private let library: GameLibrary
    private var insights: [UUID: (state: State, insight: GameInsight)] = [:]
    @ObservationIgnored private var work: Task<Void, Never>?

    /// Wovon die Einsicht abhängt. Eine Auswertung ändert sich nicht mehr, wenn sie einmal da ist.
    private struct State: Equatable {
        var moves: Int, outcome: GameOutcome?, isReviewed: Bool
        init(_ record: GameRecord) { moves = record.moves.count; outcome = record.outcome; isReviewed = record.review != nil }
    }

    public init(library: GameLibrary) { self.library = library }

    /// `nil`, solange `update()` die Partie noch nicht gelesen hat.
    public subscript(id: UUID) -> GameInsight? {
        guard let record = library[id], let known = insights[id], known.state == State(record) else { return nil }
        return known.insight
    }

    /// Liest neue und geänderte Partien im Hintergrund, zuletzt gespielte zuerst.
    public func update() async {
        let previous = work
        let task = Task {
            await previous?.value
            for record in library.records.played where record.isFinished && self[record.id] == nil {
                let insight = await Task.detached(priority: .utility) { GameInsight(record) }.value
                insights[record.id] = (State(record), insight)
            }
        }
        work = task
        await task.value
    }

    /// Zählende Partien vor dieser, zuletzt gespielte zuerst. Ohne Angabe alle.
    private func games(before record: GameRecord? = nil) -> [GameRecord] {
        library.records.played.filter { $0.countsForProgress && $0.id != record?.id && $0.lastPlayedAt <= record?.lastPlayedAt ?? .distantFuture }
    }

    /// Die neueste der letzten Partien, der noch die Auswertung fehlt. Ältere ändern an Vorsatz und Schnitt kaum etwas
    /// und kosten nur Akku.
    public var awaitingReview: GameRecord? { games().prefix(Self.window).first { $0.review == nil } }

    // MARK: - Eigener Schnitt

    public func usualPlay(before record: GameRecord) -> UsualPlay? {
        let stats = games(before: record).lazy.compactMap { game in game.review?.stats(for: game.playerSide) }.prefix(Self.averaged)
        guard stats.count >= Self.minimum else { return nil }
        func mean(_ value: (SideStats) -> Double) -> Double { stats.map(value).reduce(0, +) / Double(stats.count) }
        return UsualPlay(games: stats.count, accuracy: mean(\.accuracy),
                         bestMoveShare: mean { $0.moves == 0 ? 0 : 100 * Double($0.bestMoves) / Double($0.moves) },
                         errors: mean { Double($0.errors) })
    }

    // MARK: - Vorsatz

    /// Vorsatz für die nächste Partie, oder der, mit dem der Spieler in `record` ging.
    /// Er folgt aus dem häufigsten Muster und wechselt von selbst, wenn ein anderes häufiger wird.
    public func resolution(before record: GameRecord? = nil) -> Resolution? {
        let recent = slips(before: record, limit: Self.window)
        guard recent.count >= Self.minimum else { return nil }
        return Resolution.mostNeeded(for: recent.joined().map(\.lapse), atLeast: Self.minimum)
    }

    /// `nil` ohne Vorsatz oder solange die Partie nicht ausgewertet ist.
    public func balance(of record: GameRecord) -> ResolutionBalance? {
        guard record.countsForProgress, record.review != nil, let own = self[record.id], let resolution = resolution(before: record) else { return nil }
        let games = slips(before: record, limit: Self.window - 1).reversed() + [own.slips]
        return ResolutionBalance(resolution: resolution, counts: games.map { $0.count { resolution.addresses($0.lapse) } })
    }

    private func slips(before record: GameRecord?, limit: Int) -> [[Slip]] {
        Array(games(before: record).lazy.filter { $0.review != nil }.compactMap { self[$0.id]?.slips }.prefix(limit))
    }

    /// Es sind noch zu wenige Partien ausgewertet, um etwas zu erkennen, das sich wiederholt.
    public var awaitsResolutionGames: Bool { games().lazy.filter { $0.review != nil }.prefix(Self.minimum).count < Self.minimum }

    // MARK: - Eigene Spielstärke

    /// Geschätzt aus Ergebnissen gegen Gegner bekannter Stärke. Nach einer eigenen Angabe zählt nur, was danach gespielt wurde.
    /// `nil`, solange die App dafür zu wenig weiß.
    public func strength(stated: StatedStrength? = nil) -> PlayerStrength? {
        let results = games().lazy.filter { game in stated.map { game.lastPlayedAt > $0.since } ?? true }
            .compactMap { game -> (elo: Double, points: Double)? in
                guard let elo = game.opponent?.referenceElo ?? game.online?.opponentRating, let outcome = game.outcome else { return nil }
                return (Double(elo), outcome.winner.map { $0 == game.playerSide ? 1 : 0 } ?? 0.5)
            }.prefix(Self.rated)
        let played = Array(results)
        guard stated != nil || played.count >= Self.minimum else { return nil }
        if let stated, played.isEmpty { return PlayerStrength(elo: stated.elo, games: 0, isStated: true) }
        let start = stated.map { Double($0.elo) } ?? played.map(\.elo).reduce(0, +) / Double(played.count)
        // Eine Angabe wiegt mehr, sonst kippte sie schon mit der ersten Niederlage.
        return PlayerStrength(elo: Self.estimate(played, from: start, draws: stated == nil ? 2 : 6), games: played.count, isStated: stated != nil)
    }

    /// Die Stärke, bei der genau diese Ergebnisse zu erwarten wären. Der Ausgangspunkt zählt wie einige Remis (`draws`),
    /// sonst wäre sie nach lauter Siegen unendlich.
    private static func estimate(_ results: [(elo: Double, points: Double)], from start: Double, draws: Int) -> Int {
        let all = results + Array(repeating: (start, 0.5), count: draws)
        let points = all.map(\.points).reduce(0, +)
        var range = Double(StrengthScale.maia.elo.lowerBound)...Double(StrengthScale.maia.elo.upperBound)
        while range.upperBound - range.lowerBound > 1 {
            let middle = (range.lowerBound + range.upperBound) / 2
            let expected = all.map { 1 / (1 + pow(10, ($0.elo - middle) / 400)) }.reduce(0, +)
            range = expected < points ? middle...range.upperBound : range.lowerBound...middle
        }
        // Genauer, als es ein paar Partien hergeben, wäre geflunkert.
        return Int((range.lowerBound / 50).rounded()) * 50
    }

    // MARK: - Passende Stärke

    /// Nach je drei gleichen Ergebnissen gegen dieselbe Stärke, sonst käme die Frage nach jeder weiteren Partie wieder.
    public func strengthAdvice(after record: GameRecord) -> StrengthAdvice? {
        guard record.countsForProgress, let opponent = record.opponent, let winner = record.outcome?.winner else { return nil }
        let choice = OpponentChoice(opponent), isWon = winner == record.playerSide
        let streak = 1 + games(before: record).filter { $0.opponent != nil }.prefix { game in
            guard let other = game.opponent.map(OpponentChoice.init), let winner = game.outcome?.winner else { return false }
            return other.engine == choice.engine && other.elo == choice.elo && (winner == game.playerSide) == isWon
        }.count
        guard streak % Self.minimum == 0 else { return nil }
        var next = choice
        next.wish = isWon ? choice.scale.stronger(than: choice.elo) : choice.scale.weaker(than: choice.elo)
        // Am Ende der Skala gibt es nichts vorzuschlagen.
        return next.elo == choice.elo ? nil : StrengthAdvice(isStronger: isWon, streak: streak, choice: next)
    }
}
