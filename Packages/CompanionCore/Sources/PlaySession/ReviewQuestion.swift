import Analysis
import Coach

/// Was der Nutzer zu einem Zug der ausgewerteten Partie fragen kann.
public enum ReviewQuestion: Hashable, Sendable {
    /// Diese drei beantwortet die App selbst: was besser gewesen wäre, was am gespielten Zug schlecht war und wie es am stärksten weiterginge.
    case better, flaw, reply
    /// Nur mit verbundener KI.
    case coach(CoachQuestion)
}

/// Welche Fragen zu einem Zug passen und wie sie heißen, hängt davon ab, wer gezogen hat und wie gut.
extension ReviewSession {
    /// Mehr auf einmal liest niemand. Die übrigen rücken nach, sobald eine beantwortet ist.
    static let questionCount = 3

    /// Was sich als Nächstes fragen lässt, das Naheliegende zuerst.
    /// `knowsBetter`: Nach einer Aufgabe steht der bessere Zug schon da, offen ist dann, was am gespielten schlecht war.
    public func openQuestions(at ply: Int, asked: [ReviewQuestion] = [], knowsBetter: Bool = false) -> [ReviewQuestion] {
        guard let move = move(at: ply) else { return [] }
        let isOwn = move.side == side, isWeak = move.judgement != .best && move.judgement != .good
        let better: [ReviewQuestion] = knowsBetter ? [.flaw] : betterMove(at: ply) == nil ? [] : [.better]
        let reply: [ReviewQuestion] = reply(at: ply) == nil ? [] : [.reply]
        let model = questions(at: ply).map(ReviewQuestion.coach)
        // Zum eigenen Zug zuerst, was daran war, zum Zug des Gegners zuerst, was sich daraus machen lässt.
        // Was der Gegner vorhat, fragt man nach seinem guten Zug. Sonst geht vor, worauf es jetzt ankommt.
        let all = (isOwn ? better + reply : reply + better) + (isOwn == isWeak ? model : model.reversed())
        return Array(all.filter { !asked.contains($0) }.prefix(Self.questionCount))
    }

    /// Nennt den Gegner, wo es um seinen Zug geht. Zu zweit steht dort der Name.
    public func text(of question: ReviewQuestion, at ply: Int) -> String {
        let move = move(at: ply), isOwn = move?.side == side
        let name = record.isTwoPlayer ? record.name(of: side.opposite) : nil
        let isMistake = [.mistake, .blunder].contains(move?.judgement)
        switch question {
        case .better where !isOwn: return "Was wäre für \(name ?? "meinen Gegner") besser gewesen?"
        // Nach einem guten Zug klänge „besser“, als wäre er keiner gewesen.
        case .better: return move?.judgement == .good ? "Was wäre noch besser gewesen?" : "Was wäre besser gewesen?"
        case .flaw: return "Was ging bei meinem Zug schief?"
        case .reply where isOwn: return isMistake ? "Wie kann \(name ?? "mein Gegner") das ausnutzen?" : "Wie antwortet \(name ?? "mein Gegner") am besten?"
        case .reply: return isMistake ? "Wie nutze ich das aus?" : "Was ist jetzt mein bester Zug?"
        case .coach(let question): return question.text
        }
    }
}
