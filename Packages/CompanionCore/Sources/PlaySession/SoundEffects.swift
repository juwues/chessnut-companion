import ChessDomain
import Foundation

/// Ein Klang der App. Die Töne des Bretts selbst sind `BoardTone`.
public enum SoundCue: String, CaseIterable, Sendable {
    /// Eine Figur setzt auf Holz auf, eine geschlagene fällt dabei um, oder König und Turm setzen nacheinander auf.
    case move, capture, castle
    /// Eine Aufgabe in der Besprechung ist gelöst.
    case solved
    /// Der Live-Coach meldet sich, und auf dem Tisch soll man es mitbekommen.
    case nudge
    case win

    public init(_ move: PlayedMove) {
        self = move.san.hasPrefix("O-O") ? .castle : move.isCapture ? .capture : .move
    }

    /// Kündigt etwas an, statt eine Figur hörbar zu machen.
    var isMelody: Bool { self == .solved || self == .nudge || self == .win }

    /// So lange hat die Figur für sich, bevor eine Melodie beginnt. Die geschlagene muss erst liegen.
    public var pause: Duration { self == .capture ? .milliseconds(600) : .milliseconds(350) }
}

/// Was in einer Partie gerade klingen könnte. Aus zwei Ständen ergibt sich, was neu dazugekommen ist.
public struct SoundMoment: Equatable, Sendable {
    let game: UUID
    let ply: Int
    /// Der letzte Zug, wenn man ihn auf dem Bildschirm hört.
    let move: SoundCue?
    let isWon: Bool
    /// Halbzug, zu dem der Live-Coach sich gerade meldet.
    var nudge: Int?
    /// Neben dem Brett schaut niemand auf den Bildschirm.
    var isNudgeAudible = false

    /// Wer eine Partie öffnet, fortsetzt oder zurücknimmt, hört nichts, denn da ist nichts geschehen.
    func cues(since old: SoundMoment?) -> [SoundCue] {
        guard let old, old.game == game else { return [] }
        return [ply > old.ply ? move : nil, nudge != nil && nudge != old.nudge && isNudgeAudible ? .nudge : nil, isWon && !old.isWon ? .win : nil].compactMap(\.self)
    }
}

extension GameSession {
    /// `isAtBoard`: Am Bluetooth-Schachbrett klingt die echte Figur.
    /// `reads`: Was angesagt wird, braucht keinen Klang dazu.
    public func soundMoment(isAtBoard: Bool, reads: ReadAloud) -> SoundMoment {
        let move = game.lastMove.flatMap { last in
            let isOwn = isTwoPlayer || last.side == playerSide
            // An zwei Geräten im selben Raum ist der Zug des anderen schon von dort zu hören.
            let isHeardElsewhere = isAtBoard || record.nearby?.place == .there || !isOwn && (remote != nil && online == nil || reads.contains(.moves) && readable.contains(.moves))
            return isHeardElsewhere ? nil : SoundCue(last)
        }
        return SoundMoment(game: id, ply: game.moves.count, move: move, isWon: isWonHere,
                           nudge: talk.flatMap { $0.kind == .mistake ? $0.ply : nil }, isNudgeAudible: isAtBoard && !reads.contains(.coach))
    }
}

@MainActor public protocol SoundOutput: AnyObject {
    func play(_ cue: SoundCue)
}

/// Entscheidet, was wann klingt.
@MainActor public final class SoundEffects {
    private let output: any SoundOutput
    private let narrator: Narrator
    private let isOn: @MainActor () -> Bool
    private let pause: (SoundCue) -> Duration
    private var last: SoundMoment?
    private var melodyStart = ContinuousClock.now

    public init(output: any SoundOutput, narrator: Narrator, pause: @escaping (SoundCue) -> Duration = \.pause, isOn: @escaping @MainActor () -> Bool) {
        self.output = output
        self.narrator = narrator
        self.pause = pause
        self.isOn = isOn
    }

    /// `isAudible`: Ist die App nicht zu sehen, bleibt es still und wird auch später nicht nachgeholt.
    public func follow(_ moment: SoundMoment?, isAudible: Bool = true) {
        let old = last
        last = moment
        guard isAudible else { return }
        moment?.cues(since: old).forEach(play)
    }

    public func play(_ cue: SoundCue) {
        guard isOn() else { return }
        guard cue.isMelody else {
            melodyStart = .now + pause(cue)
            return output.play(cue)
        }
        let start = melodyStart
        guard start > .now || narrator.isSpeaking else { return output.play(cue) }
        Task {
            try? await Task.sleep(until: start, clock: .continuous)
            await narrator.untilQuiet()
            output.play(cue)
        }
    }
}
