#if DEBUG
import ChessDomain
import Foundation
import PlaySession

/// Was auf den Telefonen in den Bildern der Einführung zu sehen ist, mit `-telefon <Name>`. Fotografiert von `scripts/pictures.sh`, eingebaut von `scripts/intro-pictures/`.
enum DemoPhone: String {
    /// Partie gegen den Computer, ganz am Anfang und nach drei Zügen.
    case start, game = "partie"
    /// Dieselbe Partie an zwei Geräten: dieses spielt gegen Anna, dieses gegen Ben.
    case anna, ben

    var partnerName: String? { self == .anna ? "Anna" : self == .ben ? "Ben" : nil }

    @MainActor private var record: GameRecord {
        func moves(_ text: String) -> [ChessMove] { text.split(separator: " ").compactMap { ChessMove(uci: String($0)) } }
        switch self {
        case .start: return GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white)
        case .game: return GameRecord(opponent: .maia(.small, elo: 1500), playerSide: .white, moves: moves("e2e4 d7d5 e4d5 d8d5 b1c3 d5a5"))
        case .anna, .ben:
            var record = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: self == .anna ? .white : .black), isHost: true, partnerName: partnerName))
            record.moves = moves("e2e4 e7e5")
            return record
        }
    }

    @MainActor func show(in model: AppModel) {
        let record = self.record
        model.seed([record])
        model.resume(record)
    }
}
#endif
