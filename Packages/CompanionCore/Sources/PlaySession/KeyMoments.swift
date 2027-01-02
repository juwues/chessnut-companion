import ChessDomain
import Foundation

/// Die Zeitfolgen der besonderen Momente einer Partie. Hier stehen nur die Zeitpunkte, was dann zu sehen ist, entscheidet der Bildschirm.

/// Ein Schritt und wann er beginnt, vom Anfang der Folge an gerechnet.
public struct Mark<Step: Equatable & Sendable>: Equatable, Sendable {
    public let step: Step
    public let time: Duration
}

/// Das Ende einer Partie. Erst wirkt der letzte Zug, dann kommt das Ergebnis, und ein Sieg wird gefeiert.
public struct GameEnding: Equatable, Sendable {
    public enum Step: Int, Comparable, Sendable {
        /// Der letzte Zug steht für sich.
        case pause
        /// Das Brett legt sich auf den Tisch, ringsum wird es leer.
        case table
        /// Der geschlagene König kippt um …
        case fall
        /// … und schlägt gleich auf.
        case impact
        /// Der Bildschirm rückt für das Ergebnis zurecht.
        case result
        /// Es steht da. Fanfare, Vibration und Konfetti kommen in diesem einen Moment.
        case cheer

        public static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// Wo das Ende zu sehen ist.
    public enum Place: Equatable, Sendable {
        /// Niemand schaut hin, das Ergebnis steht sofort da.
        case unseen
        /// Mit „Bewegung reduzieren“: dieselbe Pause, aber nichts kippt oder dreht sich.
        case still
        case screen
        /// Am Bluetooth-Schachbrett. Der Blick geht erst vom Brett zum iPhone, deshalb dauert die Pause länger.
        case board(in3D: Bool)
    }

    public let marks: [Mark<Step>]

    /// Von der Stellung, in der der König fällt, bis er aufschlägt, und bis er liegt.
    public static let fallLength = Duration.milliseconds(620)
    /// So lange braucht der Umbau des Bildschirms, bis das Neue darauf erscheint.
    private static let rearranging = Duration.milliseconds(320)

    /// `move`: der Zug, der die Partie beendet hat. `nil` bei Aufgabe, Zeit oder Einigung. `isWon`: Es wird gefeiert.
    public init(at place: Place, move: PlayedMove?, isMate: Bool, isWon: Bool) {
        guard place != .unseen, move != nil || isWon else {
            marks = [Mark(step: .cheer, time: .zero)]
            return
        }
        var marks = [Mark(step: Step.pause, time: .zero)], time = Duration.zero
        if let move {
            time = place != .still && move.move.promotion != nil ? PieceExchange.landing : .milliseconds(250)
            if case .board = place { time += .milliseconds(900) } else { time += .milliseconds(500) }
        } else {
            time = .milliseconds(300)
        }
        if isWon {
            if place == .screen {
                marks.append(Mark(step: .table, time: time))
                // Erst wenn es liegt und einen Augenblick steht, geht es weiter.
                time += .milliseconds(750)
            }
            if isMate, place == .screen || place == .board(in3D: true) {
                marks.append(Mark(step: .fall, time: time))
                // Der Klang hat selbst einen kurzen Anlauf.
                marks.append(Mark(step: .impact, time: time + Self.fallLength - .milliseconds(180)))
                time += Self.fallLength + .milliseconds(200)
            }
        }
        self.marks = marks + Self.result(at: time)
    }

    static func result(at time: Duration) -> [Mark<Step>] { [Mark(step: .result, time: time), Mark(step: .cheer, time: time + rearranging)] }
}

/// Der Weg von einer anderen Seite in die Partie: Erst ist nur das Brett zu sehen, dann kommt der Rest.
public struct GameEntrance: Equatable, Sendable {
    public enum Step: Int, Comparable, Sendable {
        /// Die alte Seite geht.
        case waiting
        /// Das Brett kommt an seinen Platz.
        case board
        /// Es richtet sich zum Ziehen auf.
        case turn
        /// Was zum Spielen dazugehört, erscheint.
        case rest
        /// Auch die Kopfleiste. iOS baut sie neu auf, das soll nicht in die Drehung fallen.
        case all

        public static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Way: Equatable, Sendable {
        /// Das Brett erscheint.
        case appears
        /// Es liegt schon auf der Seite davor und bleibt dasselbe.
        case stays
        /// Mit „Bewegung reduzieren“ blendet alles nur ein.
        case still
    }

    public let way: Way
    public let marks: [Mark<Step>]

    /// `staysOnTable`: Am Bluetooth-Schachbrett bleibt es in 3D und dreht sich nicht.
    public init(_ way: Way, staysOnTable: Bool) {
        self.way = way
        let board: Duration, stands: Duration
        switch way {
        case .appears: (board, stands) = (.milliseconds(240), .milliseconds(1000))
        // Erst wenn die alte Seite weg ist, sonst wäre beim Gleiten ein zweites, verblassendes Brett zu sehen.
        case .stays: (board, stands) = (.milliseconds(280), .milliseconds(880))
        case .still: (board, stands) = (.milliseconds(240), .milliseconds(460))
        }
        let isTurning = way != .still && !staysOnTable
        // Der Rest kommt, während die Figuren auf dem flachen Brett erscheinen.
        let rest = isTurning ? stands + .milliseconds(560) : stands
        marks = [Mark(step: .waiting, time: .zero), Mark(step: .board, time: board)] + (isTurning ? [Mark(step: .turn, time: stands)] : [])
            + [Mark(step: .rest, time: rest), Mark(step: .all, time: rest + .milliseconds(140))]
    }

    public var length: Duration { marks.last?.time ?? .zero }
}

/// Die Umwandlung: Der Bauer zieht, steht einen Moment und geht vom Brett, die neue Figur kommt von außen an seine Stelle.
public enum PieceExchange {
    /// Ab dem Zug gerechnet.
    public static let start = Duration.milliseconds(470)
    public static let leaving = Duration.milliseconds(260), arriving = Duration.milliseconds(340)
    /// So lange ist der Bauer schon unterwegs, wenn die neue Figur kommt.
    public static let gap = Duration.milliseconds(160)
    /// Die neue Figur steht.
    public static let landing = start + gap + arriving
}

extension Duration {
    public var inSeconds: Double { self / .seconds(1) }
}
