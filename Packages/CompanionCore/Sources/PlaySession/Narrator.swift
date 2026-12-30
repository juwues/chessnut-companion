import ChessDomain
import Foundation

/// Was vorgelesen wird. Leer heißt: nichts.
public struct ReadAloud: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Alles, was der Coach sagt, auch Tipps.
    public static let coach = ReadAloud(rawValue: 1)
    /// Züge, die der Nutzer am Brett nachziehen muss, und warum dort einer nicht geht.
    public static let moves = ReadAloud(rawValue: 2)
    public static let all: ReadAloud = [.coach, .moves]

    /// Alle Varianten, die sich daraus bilden lassen, von nichts bis alles.
    public var choices: [ReadAloud] { (0...Self.all.rawValue).map(ReadAloud.init).filter { isSuperset(of: $0) } }

    /// Ändert nur, was in dieser Partie zur Wahl steht.
    public func choosing(_ choice: ReadAloud, of offered: ReadAloud) -> ReadAloud { subtracting(offered).union(choice) }
}

/// Was gerade vorzulesen wäre. Aus zwei Ständen ergibt sich, was neu dazugekommen ist.
public struct Narration: Equatable, Sendable {
    let game: UUID
    let ply: Int
    /// Letzter Zug, wenn ihn der Nutzer am Brett nachziehen muss.
    let move: String?
    let coach: [String]
    /// Warum der Zug nicht geht, der gerade auf dem Brett steht.
    var refusal: String?

    public func only(_ parts: ReadAloud) -> Narration {
        Narration(game: game, ply: ply, move: parts.contains(.moves) ? move : nil, coach: parts.contains(.coach) ? coach : [],
                  refusal: parts.contains(.moves) ? refusal : nil)
    }
}

extension GameSession {
    /// Was es in dieser Partie überhaupt vorzulesen gibt: Online spricht kein Coach, zu zweit zieht jeder selbst.
    public var readable: ReadAloud { [hasCoach ? .coach : [], isTwoPlayer ? [] : .moves] }

    public var narration: Narration {
        // Eigene Züge kommen vom Brett, die muss niemand hören. Zu zweit gilt das für beide.
        let move = game.lastMove.flatMap { isTwoPlayer || $0.side == playerSide ? nil : MoveWording($0).spoken }
        let refusal = refusal?.text
        guard let side = talk?.side ?? remark?.side else { return Narration(game: id, ply: game.moves.count, move: move, coach: [], refusal: refusal) }
        var coach = talk.map { talk in talk.isOpen ? talk.messages.map(\.text) : [talk.teaser].compactMap(\.self) } ?? remark?.messages.map(\.text) ?? []
        // Zu zweit hören beide mit, da muss klar sein, wer gemeint ist.
        if isTwoPlayer, let first = coach.first { coach[0] = "Für \(name(of: side)): \(first)" }
        return Narration(game: id, ply: game.moves.count, move: move, coach: coach, refusal: refusal)
    }
}

extension MoveWording {
    /// Mit Startfeld, denn die Figur muss man am Brett erst finden: „Bauer von e7 nach e5, Schach“
    var spoken: String {
        let name = piece.kind.germanName
        let full = namesOrigin || !text.hasPrefix(name) ? text : "\(name) von \(origin)\(text.dropFirst(name.count))"
        return full + (isCheckmate ? ", Schachmatt" : isCheck ? ", Schach" : "")
    }
}

@MainActor public protocol SpeechOutput: AnyObject {
    /// Kehrt zurück, sobald der Satz gesprochen oder mit `stop` abgebrochen ist.
    func speak(_ text: String) async
    func stop()
    /// Vorerst kommt nichts mehr, andere Töne dürfen wieder laut werden.
    func rest()
}

/// Liest Züge und Coach der Reihe nach vor. Ist der Coach fertig oder geschlossen, verstummt er. Ein Zug wird immer zu Ende gesagt, ebenso,
/// warum einer nicht geht, denn die Figur hebt man dabei schon wieder an.
@MainActor public final class Narrator {
    private enum Topic { case move, coach, refusal }

    private let output: any SpeechOutput
    private var last: Narration?
    private var queue: [(topic: Topic, text: String)] = []
    private var current: Topic?
    private var worker: Task<Void, Never>?

    public init(output: any SpeechOutput) { self.output = output }

    public var isSpeaking: Bool { worker != nil }
    public func untilQuiet() async { await worker?.value }

    /// `nil`, solange nichts vorgelesen werden soll. Danach ist sofort Ruhe.
    public func follow(_ narration: Narration?) {
        let old = last
        last = narration
        guard let narration else {
            queue = []
            if current != nil { output.stop() }
            return
        }
        let isSameGame = old?.game == narration.game
        let known = isSameGame ? old?.coach ?? [] : []
        let isContinued = narration.coach.starts(with: known)
        if !isContinued {
            queue.removeAll { $0.topic == .coach }
            if current == .coach { output.stop() }
        }
        let isNewRefusal = narration.refusal != nil && (!isSameGame || narration.refusal != old?.refusal)
        if isNewRefusal || narration.refusal == nil { queue.removeAll { $0.topic == .refusal } }
        if isNewRefusal, let refusal = narration.refusal { queue.append((.refusal, refusal)) }
        // Nach dem Zurücknehmen steht wieder ein Zug da, den man schon gehört hat.
        if let move = narration.move, !isSameGame || narration.ply > old?.ply ?? 0 { queue.append((.move, move)) }
        queue += narration.coach.dropFirst(isContinued ? known.count : 0).map { (.coach, $0) }
        work()
    }

    private func work() {
        guard worker == nil, !queue.isEmpty else { return }
        worker = Task {
            while !queue.isEmpty {
                let next = queue.removeFirst()
                current = next.topic
                await output.speak(next.text)
                current = nil
            }
            worker = nil
            output.rest()
        }
    }
}
