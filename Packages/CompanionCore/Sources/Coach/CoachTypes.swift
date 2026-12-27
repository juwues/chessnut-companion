import Analysis
import ChessDomain
import EngineKit

/// Stufen wie bei einem guten Trainer: erst fragen, dann zeigen.
public enum HintLevel: Int, Codable, Sendable, CaseIterable, Hashable {
    case question, idea, solution
}

/// Zeichnung auf dem Brett, passend zum Text.
public struct BoardAnnotation: Hashable, Sendable, Codable {
    public enum Tone: String, Codable, Sendable, Hashable, CaseIterable { case good, bad, neutral }

    public struct Arrow: Hashable, Sendable, Codable {
        public var from: Square
        public var to: Square
        public var tone: Tone
        public init(from: Square, to: Square, tone: Tone) { self.from = from; self.to = to; self.tone = tone }
    }

    public struct Mark: Hashable, Sendable, Codable {
        public var square: Square
        public var tone: Tone
        public init(square: Square, tone: Tone) { self.square = square; self.tone = tone }
    }

    public var arrows: [Arrow]
    public var marks: [Mark]
    public init(arrows: [Arrow] = [], marks: [Mark] = []) { self.arrows = arrows; self.marks = marks }
    public static let none = BoardAnnotation()
}

public struct CoachMessage: Hashable, Sendable, Codable {
    public var text: String
    public var annotation: BoardAnnotation
    public init(text: String, annotation: BoardAnnotation = .none) { self.text = text; self.annotation = annotation }
}

/// Alle drei Stufen eines Tipps. Sie entstehen zusammen, damit Weiterblättern nichts kostet.
public struct HintSet: Hashable, Sendable, Codable {
    public var question: CoachMessage
    public var idea: CoachMessage
    public var solution: CoachMessage
    public init(question: CoachMessage, idea: CoachMessage, solution: CoachMessage) {
        self.question = question; self.idea = idea; self.solution = solution
    }

    public subscript(level: HintLevel) -> CoachMessage {
        switch level {
        case .question: question
        case .idea: idea
        case .solution: solution
        }
    }
}

/// Ein gespielter Zug mit allem, was die Engine dazu weiß. Bewertungen aus Sicht der ziehenden Seite.
public struct MoveFacts: Sendable {
    /// Stellung vor dem Zug.
    public let before: ChessGame
    public let after: ChessGame
    public let move: ChessMove
    public let scoreBefore: Score
    public let scoreAfter: Score
    /// Beste Variante statt des Zugs.
    public let best: [ChessMove]
    /// Beste Antwort auf den Zug.
    public let reply: [ChessMove]
    public let judgement: MoveJudgement

    /// `nil`, wenn der Zug in der Stellung nicht erlaubt ist.
    public init?(before: ChessGame, move: ChessMove, scoreBefore: Score, scoreAfter: Score,
                 best: [ChessMove], reply: [ChessMove], judgement: MoveJudgement? = nil) {
        // Ohne Vorgeschichte: Aufgabe oder Vereinbarung dürfen die Züge nicht sperren.
        guard let start = ChessGame(fen: before.fen) else { return nil }
        var after = start
        guard (try? after.play(move)) != nil else { return nil }
        self.before = start
        self.after = after
        self.move = move
        self.scoreBefore = scoreBefore
        self.scoreAfter = scoreAfter
        self.best = best
        self.reply = reply
        self.judgement = judgement ?? MoveClassifier.judgement(
            before: scoreBefore, after: scoreAfter, isBest: best.first == move || start.legalMoves.count == 1)
    }

    public var side: Side { before.sideToMove }
    public var winBefore: Double { WinProbability.percent(for: scoreBefore) }
    public var winAfter: Double { WinProbability.percent(for: scoreAfter) }

    /// Schwach genug, um den Spieler zu unterbrechen. In klar gewonnener oder verlorener Stellung stört es nur.
    public var deservesNudge: Bool {
        (judgement == .mistake || judgement == .blunder) && winBefore >= 5 && winAfter < 85
    }
}

/// Ein Lernmoment der Partie. `ply` verweist auf `GameReview.moves`.
public struct CoachMoment: Hashable, Sendable, Codable, Identifiable {
    public var ply: Int
    public var title: String
    public var message: CoachMessage
    public var id: Int { ply }
    public init(ply: Int, title: String, message: CoachMessage) { self.ply = ply; self.title = title; self.message = message }
}

public struct CoachReport: Hashable, Sendable, Codable {
    public var summary: String
    public var moments: [CoachMoment]
    /// Konkrete Übungsempfehlung.
    public var training: String
    public init(summary: String, moments: [CoachMoment], training: String) {
        self.summary = summary; self.moments = moments; self.training = training
    }
}

public enum CoachError: Error, Equatable, Sendable {
    case missingKey
    case invalidKey
    /// Zu viele Anfragen in kurzer Zeit, gleich geht es wieder.
    case rateLimited
    /// Für heute aufgebraucht, neue Versuche bringen nichts.
    case dailyLimit
    case overloaded
    case offline
    case refused
    case unusableAnswer
    case server(Int, String)

    /// Betrifft nicht nur diese eine Antwort: Der Nutzer soll erfahren, warum gerade der eingebaute Coach spricht.
    public var isOutage: Bool {
        switch self {
        case .invalidKey, .rateLimited, .dailyLimit, .overloaded, .offline, .server: true
        // Einzelne Absagen fängt der lokale Text unbemerkt auf, und wer getrennt hat, weiß Bescheid.
        case .missingKey, .refused, .unusableAnswer: false
        }
    }
}

/// Der sprachliche Teil über ein LLM. Was `LocalCoach` selbst weiß, wird hier gar nicht erst angefragt.
public protocol ChessCoach: Sendable {
    /// Idee und Lösung zu einer Frage, die der Spieler schon liest.
    func hints(following question: CoachMessage, for game: ChessGame, evaluation: PositionEvaluation,
               player: Side, playerElo: Int) async throws -> HintSet
    /// Warum ein Zug schwach war, wenn kein klares Motiv erkennbar ist.
    func explain(_ mistake: MoveFacts, playerElo: Int) async throws -> CoachMessage
    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport
    /// Antwort auf eine Frage zum Zug `ply` der ausgewerteten Partie.
    func answer(_ question: CoachQuestion, on ply: Int, of review: GameReview, in game: ChessGame, player: Side, playerElo: Int) async throws -> CoachMessage
}

/// Fragen, die der Nutzer in der Auswertung antippen kann. Feste Fragen statt freier Eingabe:
/// So steht vorher fest, welche Fakten die Antwort braucht.
public enum CoachQuestion: String, Sendable, CaseIterable {
    case warningSign, opponentIdea, keyPoint

    public var text: String {
        switch self {
        case .warningSign: "Woran hätte ich das erkannt?"
        case .opponentIdea: "Was hat mein Gegner jetzt vor?"
        case .keyPoint: "Worauf kommt es jetzt an?"
        }
    }
}
