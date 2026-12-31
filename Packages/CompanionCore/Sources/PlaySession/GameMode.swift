/// Spielart einer Partie und was darin gilt. Eine neue Spielart legt es hier fest, statt an jeder Stelle nachzufragen.
enum GameMode: Sendable {
    case computer
    /// Zwei Menschen am selben Brett.
    case shared
    /// Zwei Menschen an zwei iPhones im selben Raum, siehe `NearbyPlay`.
    case nearby
    /// Dieselbe Partie, aber gezogen wird gerade nur am anderen iPhone.
    case watching
    /// Über Lichess. Züge, Uhr und Ergebnis führt der Server.
    case online

    /// Der Gegner sitzt an einem anderen Gerät, siehe `RemotePlay`.
    var isRemote: Bool { self == .nearby || self == .watching || self == .online }
    /// Coach, Tipp und jede Engine-Suche. Lichess verbietet sie, an zwei iPhones gilt dazu `NearbyGame.help`.
    var allowsHelp: Bool { self != .online && self != .watching }
    /// Mit dem Gegner an einem anderen Gerät braucht das Zurücknehmen dessen Zustimmung, siehe `RemotePlay.ask`.
    var allowsTakeBack: Bool { !isRemote }
    var allowsHandover: Bool { !isRemote }
    /// Remis können nur zwei Menschen am selben Brett sofort vereinbaren.
    var allowsAgreedDraw: Bool { self == .shared }
    /// Folgenlos abbrechen, solange nicht beide gezogen haben.
    var allowsAbort: Bool { self == .online }
    /// Die Uhr lässt sich anhalten: von Hand, im Hintergrund und solange jemand das Brett aufbaut.
    var isClockLocal: Bool { !isRemote }
}

extension GameRecord {
    /// Kann sich durch eine Übergabe mitten in der Partie ändern.
    var mode: GameMode {
        if online != nil { return .online }
        return switch nearby?.place {
        case .apart: .nearby
        case .there: .watching
        case .here, nil: isTwoPlayer ? .shared : .computer
        }
    }
    /// Coach und Tipps an diesem Gerät.
    var allowsHelp: Bool { mode.allowsHelp && (mode != .nearby || nearby.map { $0.help.includes($0.side, ownSide: $0.side) } != false) }
}
