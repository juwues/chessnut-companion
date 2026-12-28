import Foundation
import Observation
import PlaySession

/// Zwei iPhones suchen sich für eine Partie. Lebt, solange das Fenster dazu offen ist.
@MainActor @Observable
final class NearbyPairing: Identifiable {
    /// `nil`, solange der Code des anderen noch nicht gescannt ist.
    private(set) var play: NearbyPlay?
    private(set) var problem: NearbyInvitation.Problem?

    init(_ play: NearbyPlay? = nil) { self.play = play }

    func join(_ play: NearbyPlay) {
        problem = nil
        self.play = play
    }

    func reject(_ problem: NearbyInvitation.Problem) { self.problem = problem }
}
