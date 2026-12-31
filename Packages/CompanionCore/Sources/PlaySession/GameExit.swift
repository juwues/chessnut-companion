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
    /// Online wartet schon vorher jemand.
    public var exits: [GameExit] {
        guard !isEnded, online != nil || !game.moves.isEmpty else { return [] }
        return [later, draw, canAbort ? abort : resignation].compactMap(\.self)
    }

    private var later: GameExit {
        let detail = switch record.mode {
        case .computer, .shared: "Die Partie bleibt gespeichert"
        case .nearby: "Die Partie bleibt auf beiden Geräten gespeichert"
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
        case .nearby, .online:
            let isPending = remote?.asked != nil
            return GameExit(kind: .draw, title: "Remis anbieten", detail: isPending ? "Dein Gegner überlegt noch" : "Dein Gegner kann ablehnen",
                            isEnabled: remote?.isConnected == true && game.moves.count >= 2 && !isPending)
        }
    }

    private var resignation: GameExit {
        // Am zweiten Gerät muss die Aufgabe ankommen, Lichess nimmt sie auch später.
        let isPossible = nearby?.isConnected ?? online?.isSynced ?? true
        return GameExit(kind: .resign, title: "Aufgeben", detail: isTwoPlayer ? "Einer von euch verliert" : "Dein Gegner gewinnt", isEnabled: isPossible)
    }

    private var abort: GameExit {
        GameExit(kind: .abort, title: "Partie abbrechen", detail: "Sie zählt dann nicht", isEnabled: online?.isConnected == true)
    }
}
