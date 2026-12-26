import BoardLink
import ChessDomain
import Coach
import EngineKit
import PlaySession

extension GameOutcome {
    func title(for side: Side) -> String {
        guard let winner else { return "Remis" }
        return winner == side ? "Gewonnen" : "Verloren"
    }

    /// Zu zweit schauen beide auf denselben Bildschirm.
    var neutralTitle: String { winner.map { $0 == .white ? "Weiß gewinnt" : "Schwarz gewinnt" } ?? "Remis" }

    var reason: String {
        switch self {
        case .win(_, .unknown): "ohne Matt"
        case .win(_, .checkmate): "Schachmatt"
        case .win(_, .resignation): "Aufgabe"
        case .win(_, .timeout), .draw(.timeout): "Zeit abgelaufen"
        case .draw(.stalemate): "Patt"
        case .draw(.repetition): "Dreifache Wiederholung"
        case .draw(.fiftyMoves): "50-Züge-Regel"
        case .draw(.insufficientMaterial): "Zu wenig Material"
        case .draw(.agreement): "Vereinbart"
        }
    }
}

extension CoachError {
    var text: String {
        switch self {
        case .missingKey: "Verbinde Claude in den Einstellungen unter „Coach“."
        case .invalidKey: "Claude hat den Zugang abgelehnt. Trenne ihn in den Einstellungen unter „Coach“ und verbinde dich neu."
        case .rateLimited: "Dein Claude-Limit ist erreicht. Versuch es in einer Minute noch einmal."
        case .overloaded: "Claude ist gerade überlastet. Versuch es gleich noch einmal."
        case .offline: "Keine Internetverbindung."
        case .refused, .unusableAnswer: "Claude hat keine brauchbare Antwort gegeben."
        case .server(let status, _): "Claude meldet einen Fehler (\(status))."
        }
    }
}

extension BoardConnectionState {
    var text: String {
        switch self {
        case .disconnected: "Nicht verbunden"
        case .bluetoothOff: "Bluetooth ist aus"
        case .unauthorized: "Bluetooth ist für die App gesperrt"
        case .scanning: "Suche dein Brett"
        case .connecting: "Verbinde"
        case .connected: "Verbunden"
        case .reconnecting: "Verbindung verloren, verbinde neu"
        }
    }

    var isBusy: Bool {
        switch self {
        case .scanning, .connecting, .reconnecting: true
        default: false
        }
    }
}

extension OpponentPace {
    var title: String {
        switch self {
        case .instant: "Sofort"
        case .natural: "Natürlich"
        case .relaxed: "Gemütlich"
        }
    }
}

extension OpponentChoice.Engine {
    var title: String {
        switch self {
        case .maia: "Maia 3"
        case .stockfish: "Stockfish"
        }
    }

    var detail: String {
        switch self {
        case .maia: "Spielt menschlicher und macht Fehler, wie sie Menschen dieser Stärke machen."
        case .stockfish: "Spielt exakter und streut je nach Stärke absichtlich Fehler ein."
        }
    }

    /// Kurz genug für eine Zeile im Menü.
    var menuTitle: String {
        switch self {
        case .maia: "Maia 3, spielt menschlicher"
        case .stockfish: "Stockfish, spielt exakter"
        }
    }
}

extension OpponentConfig {
    /// So heißt der Gegner in Listen: Spielweise und Stärke, wie man ihn gewählt hat.
    var title: String { "\(style), \(strength)" }

    var style: String {
        switch self {
        case .maia: "Menschlich"
        case .stockfish: "Exakt"
        }
    }

    var strength: String {
        switch self {
        case .maia(_, let elo), .stockfish(let elo?): "Elo \(elo)"
        case .stockfish(nil): "volle Stärke"
        }
    }

    var engine: String {
        switch self {
        case .maia(let model, _): "Maia 3, Modell „\(model.title)“"
        case .stockfish: "Stockfish"
        }
    }
}

extension OpponentConfig? {
    /// Satzteil nach „Zuletzt“ oder „Zug 12“.
    var against: String { map { "gegen \($0.strength)" } ?? "zu zweit" }
}

extension Handover {
    /// `next`: wer die Seite danach spielt, `nil` für einen Menschen.
    func text(next: OpponentConfig?) -> String {
        "\(side == .white ? "Weiß" : "Schwarz"): \(next == nil ? "Mensch" : "Computer") ab Zug \(ply / 2 + 1)"
    }
}

extension StrengthLevel {
    var title: String {
        switch self {
        case .beginner: "Anfänger"
        case .casual: "Gelegenheitsspieler"
        case .hobby: "Hobbyspieler"
        case .club: "Vereinsspieler"
        case .tournament: "Turnierspieler"
        case .grandmaster: "Großmeister"
        case .unlimited: "Volle Stärke"
        }
    }

    /// Was dich in der Partie erwartet.
    var effect: String {
        switch self {
        case .beginner: "Lässt oft Figuren stehen und übersieht einfache Drohungen."
        case .casual: "Kennt die Grundideen, übersieht aber noch einiges."
        case .hobby: "Spielt solide und bestraft grobe Fehler."
        case .club: "Plant voraus und nutzt auch kleine Fehler aus."
        case .tournament: "Macht selten Fehler und setzt dich dauerhaft unter Druck."
        case .grandmaster: "Spielt fast fehlerfrei. Hier halten nur sehr starke Spieler mit."
        case .unlimited: "Gewinnt gegen jeden Menschen."
        }
    }
}

extension MaiaModel {
    var title: String {
        switch self {
        case .small: "Klein"
        case .medium: "Mittel"
        case .large: "Groß"
        }
    }

    var detail: String {
        switch self {
        case .small: "In der App enthalten, zieht sofort."
        case .medium: "Trifft menschliche Züge besser als das kleine Modell."
        case .large: "Am menschlichsten, braucht pro Zug etwas länger."
        }
    }
}

extension ClaudeModel {
    /// Wozu man es wählt. Der Modellname steht als `detail` darunter.
    var title: String {
        switch self {
        case .sonnet: "Gründliche Erklärungen"
        case .haiku: "Besonders günstig"
        }
    }

    var detail: String {
        switch self {
        case .sonnet: "Sonnet 5.6"
        case .haiku: "Haiku 5.5, einfachere Texte zu einem Bruchteil der Kosten"
        }
    }
}
