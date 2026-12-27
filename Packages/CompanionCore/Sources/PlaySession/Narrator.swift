import ChessDomain
import Foundation

/// Was gerade vorzulesen wäre. Aus zwei Ständen ergibt sich, was neu dazugekommen ist.
public struct Narration: Equatable, Sendable {
    let game: UUID
    let ply: Int
    /// Letzter Zug, wenn ihn der Nutzer am Brett nachziehen muss.
    let move: String?
    let coach: [String]
}

extension GameSession {
    public var narration: Narration {
        // Eigene Züge kommen vom Brett, die muss niemand hören. Zu zweit gilt das für beide.
        let move = game.lastMove.flatMap { isTwoPlayer || $0.side == playerSide ? nil : MoveWording($0).spoken }
        guard let talk else { return Narration(game: id, ply: game.moves.count, move: move, coach: []) }
        var coach = talk.isOpen ? talk.messages.map(\.text) : [talk.teaser].compactMap(\.self)
        // Zu zweit hören beide mit, da muss klar sein, wer gemeint ist.
        if isTwoPlayer, let first = coach.first { coach[0] = "Für \(name(of: talk.side)): \(first)" }
        return Narration(game: id, ply: game.moves.count, move: move, coach: coach)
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

/// Liest Züge und Coach der Reihe nach vor. Ist der Coach fertig oder geschlossen, verstummt er, ein Zug wird immer zu Ende gesagt.
@MainActor public final class Narrator {
    private enum Topic { case move, coach }

    private let output: any SpeechOutput
    private var last: Narration?
    private var queue: [(topic: Topic, text: String)] = []
    private var current: Topic?
    private var worker: Task<Void, Never>?

    public init(output: any SpeechOutput) { self.output = output }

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
