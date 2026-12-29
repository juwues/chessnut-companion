/// Spielart einer Partie und was darin gilt. Eine neue Spielart legt es hier fest, statt an jeder Stelle nachzufragen.
enum GameMode: Sendable {
    case computer
    /// Zwei Menschen am selben Brett.
    case shared
    /// Zwei Menschen an zwei iPhones im selben Raum, siehe `NearbyPlay`.
    case nearby
    /// Über Lichess. Züge, Uhr und Ergebnis führt der Server.
    case online

    /// Der Gegner sitzt an einem anderen Gerät, siehe `RemotePlay`.
    var isRemote: Bool { self == .nearby || self == .online }
    /// Coach, Tipp und jede Engine-Suche. Lichess verbietet sie, an zwei iPhones gilt dazu `NearbyGame.help`.
    var allowsHelp: Bool { self != .online }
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
    var mode: GameMode { online != nil ? .online : nearby != nil ? .nearby : isTwoPlayer ? .shared : .computer }
    /// Coach und Tipps an diesem Gerät.
    var allowsHelp: Bool { mode.allowsHelp && nearby.map { $0.help.includes($0.side, ownSide: $0.side) } != false }
    var helpLimit: Int? { nearby?.invitation.helpLimit }
}
