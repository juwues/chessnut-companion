import ChessDomain

/// Ein Weg aus einer laufenden Partie, samt dem, was dabei aus ihr wird.
public struct GameExit: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        case later, draw, resign
        /// Online, solange nicht beide gezogen haben.
        case abort
    }

    public var kind: Kind
    public var title: String
    /// Was danach mit der Partie ist oder warum es gerade nicht geht.
    public var detail: String
    public var isEnabled = true
    public var id: Kind { kind }
}

extension GameSession {
    /// Zuerst der Weg, bei dem nichts verloren geht. Leer, wo es nichts zu entscheiden gibt: vor dem ersten Zug und nach dem Ende.
    /// Online wartet schon vorher jemand. Solange das Ende noch wirkt, ändert sich an den Wegen nichts.
    public var exits: [GameExit] {
        guard !showsResult, online != nil || !game.moves.isEmpty else { return [] }
        // Wer nur zuschaut, entscheidet nicht für die beiden am anderen Gerät.
        if record.mode == .watching { return [later] }
        return [later, draw, canAbort ? abort : resignation].compactMap(\.self)
    }

    private var later: GameExit {
        let detail = switch record.mode {
        case .computer, .shared: "Die Partie bleibt gespeichert"
        case .nearby, .watching: "Die Partie bleibt auf beiden Geräten gespeichert"
        case .online: "Deine Uhr läuft bei Lichess weiter"
        }
        return GameExit(kind: .later, title: "Später weiterspielen", detail: detail)
    }

    private var draw: GameExit? {
        switch record.mode {
        case .shared: return GameExit(kind: .draw, title: "Remis vereinbaren", detail: "Ihr einigt euch auf Unentschieden")
        case .computer:
            guard hasCoach else { return nil }
            let detail = switch drawObstacle {
            case nil: "Dein Gegner kann ablehnen"
            case .tooEarly: "Frühestens nach zehn Zügen"
            case .opponentsTurn: "Sobald du am Zug bist"
            case .pending: "Dein Gegner überlegt noch"
            case .refused: "Wieder möglich nach deinem nächsten Zug"
            }
            return GameExit(kind: .draw, title: "Remis anbieten", detail: detail, isEnabled: drawObstacle == nil)
        case .nearby, .watching, .online:
            let obstacle: String? = if remote?.isConnected != true { waitForConnection }
                else if game.moves.count < 2 { "Sobald ihr beide gezogen habt" }
                else if remote?.asked != nil { "Dein Gegner überlegt noch" }
                else { nil }
            return GameExit(kind: .draw, title: "Remis anbieten", detail: obstacle ?? "Dein Gegner kann ablehnen", isEnabled: obstacle == nil)
        }
    }

    private var resignation: GameExit {
        // Am zweiten Gerät muss die Aufgabe ankommen, Lichess nimmt sie auch später.
        let isPossible = nearby?.isConnected ?? online?.isSynced ?? true
        return GameExit(kind: .resign, title: "Aufgeben", detail: !isPossible ? waitForConnection : isTwoPlayer ? "Einer von euch verliert" : "Dein Gegner gewinnt", isEnabled: isPossible)
    }

    private var abort: GameExit {
        let isPossible = online?.isConnected == true
        return GameExit(kind: .abort, title: "Partie abbrechen", detail: isPossible ? "Sie zählt dann nicht" : waitForConnection, isEnabled: isPossible)
    }

    private var waitForConnection: String { nearby?.waitReason ?? "Sobald Lichess wieder erreichbar ist" }
}
