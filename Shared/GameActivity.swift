import ActivityKit
import ChessDomain
import Foundation

/// Laufende Partie als Live-Aktivität. Alles Sichtbare kann sich ändern und steht deshalb im Zustand.
struct GameActivity: ActivityAttributes {
    typealias ContentState = LiveGame

    let game: UUID
}
