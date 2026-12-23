import Analysis
import ChessDomain
import EngineKit

public enum ClaudeModel: String, Codable, Sendable, CaseIterable, Hashable {
    case opus = "claude-opus-5-6"
    case sonnet = "claude-sonnet-5-6"
    case haiku = "claude-haiku-5-5"
}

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
    case rateLimited
    case overloaded
    case offline
    case refused
    case unusableAnswer
    case server(Int, String)
}

public protocol ChessCoach: Sendable {
    func hint(for game: ChessGame, player: Side, playerElo: Int, level: HintLevel) async throws -> CoachMessage
    func report(for game: ChessGame, review: GameReview, player: Side, playerElo: Int) async throws -> CoachReport
    /// Rückfrage zu einer Stellung. `history` enthält abwechselnd Frage und Antwort.
    func answer(_ question: String, about game: ChessGame, player: Side, playerElo: Int, history: [CoachExchange]) async throws -> CoachMessage
}

public struct CoachExchange: Hashable, Sendable, Codable {
    public var question: String
    public var answer: String
    public init(question: String, answer: String) { self.question = question; self.answer = answer }
}
