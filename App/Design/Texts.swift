import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import LichessKit
import PlaySession

extension Side {
    var title: String { self == .white ? "Weiß" : "Schwarz" }
}

/// Was es nur in dieser App gibt, erklärt überall derselbe Satz, direkt beim Bedienelement.
enum Explanation {
    static let liveCoach = "Jess meldet sich zur Unterstützung, wenn ein Zug schwach war."
    static let lichess = "Spiele online und synchronisiere deine Partien"
    static let chessCom = "Werte Partien aus, die du dort gespielt hast"
}

extension PlacementProblem {
    var title: String {
        switch self {
        case .missingKing(let side): "Der \(side == .white ? "weiße" : "schwarze") König fehlt"
        case .extraKing(let side): "Zwei \(side == .white ? "weiße" : "schwarze") Könige"
        case .pawnOnEdge(let square): "Auf \(square) kann kein Bauer stehen"
        case .tooManyPieces(let side): "Zu viele \(side == .white ? "weiße" : "schwarze") Figuren"
        case .bothInCheck: "Beide Könige stehen im Schach"
        case .over(.win(let side, _)): "\(side.opposite.title) ist schon matt"
        case .over(.draw): "Hier ist es schon remis"
        }
    }

    /// Was am Brett zu tun ist.
    var remedy: String {
        switch self {
        case .missingKing: "Stell ihn auf dein Brett, dann kann es losgehen."
        case .extraKing: "Nimm einen davon vom Brett."
        // Ob er dort angekommen ist oder nur verrutscht, weiß das Brett nicht.
        case .pawnOnEdge: "Tausch ihn gegen eine andere Figur oder stell ihn auf ein anderes Feld."
        case .tooManyPieces: "Mehr als 16 je Farbe gibt es in keiner Partie."
        case .bothInCheck: "Das kommt in keiner Partie vor. Stell eine Figur um."
        case .over: "Stell die Figuren so auf, dass es noch weitergehen kann."
        }
    }
}

extension Opening {
    /// `moveCount`: Halbzüge der ganzen Partie.
    func text(of moveCount: Int) -> String {
        knownPlies < moveCount ? "\(name), ab Zug \(knownPlies / 2 + 1) eigene Wege" : name
    }
}

extension GameInsight {
    /// Woran man die Partie wiedererkennt.
    func recognition(in record: GameRecord) -> String? {
        guard let moment else { return opening?.name }
        return record.isTwoPlayer ? moment.text(naming: record.name(of: moment.side)) : moment.text(for: record.playerSide)
    }
}

extension GameOutcome {
    /// Ohne Namen, für Partien aus dem Brettspeicher.
    var neutralTitle: String { winner.map { $0 == .white ? "Weiß gewinnt" : "Schwarz gewinnt" } ?? "Remis" }
}

extension CoachError {
    var text: String {
        switch self {
        case .missingKey: "Verbinde die KI in den Einstellungen unter „Coach Jess“."
        case .invalidKey: "Dein Zugang zur KI wurde abgelehnt. Trenne ihn in den Einstellungen unter „Coach Jess“ und verbinde dich neu."
        case .rateLimited: "Dein Claude-Limit ist erreicht. Versuch es in einer Minute noch einmal."
        case .dailyLimit: "Das Tageslimit ist erreicht. Morgen geht es weiter."
        case .overloaded: "Die KI antwortet gerade nicht. Versuch es gleich noch einmal."
        case .offline: "Keine Internetverbindung."
        case .refused, .unusableAnswer: "Die KI hat keine brauchbare Antwort gegeben."
        case .server(let status, _): "Die KI meldet einen Fehler (\(status))."
        }
    }

    /// Wo der eingebaute Coach einspringt, gehört das dazu.
    var fallbackText: String { "\(text) So lange gibt es die kurzen Erklärungen." }

    var canRetry: Bool {
        switch self {
        case .missingKey, .invalidKey, .dailyLimit: false
        case .rateLimited, .overloaded, .offline, .refused, .unusableAnswer, .server: true
        }
    }
}

extension CoachAccess {
    var title: String {
        switch self {
        case .invitation: "Einladungscode"
        case .claude: "Claude"
        }
    }

    /// Wer die Daten bekommt, für die Frage vor dem Verbinden.
    var recipient: String {
        switch self {
        case .invitation: "ein KI-Modell bei Scaleway in Frankreich"
        case .claude: "Claude von Anthropic"
        }
    }
}

extension Seating {
    var title: String {
        switch self {
        case .beside: "Nebeneinander"
        case .across: "Gegenüber"
        }
    }

    /// Vor der Partie, wo man noch nicht sieht, was es bewirkt.
    func explained(turnsBoard: Bool) -> String { self == .beside && turnsBoard ? "\(title), Brett dreht sich mit" : "\(title), Brett liegt still" }
}

extension CoachAudience {
    func title(ownSide: Side, name: (Side) -> String) -> String {
        switch self {
        case .nobody: "Aus"
        case .both: "Für beide"
        case .own: "Nur für \(name(ownSide))"
        case .partner: "Nur für \(name(ownSide.opposite))"
        }
    }

    /// Für die Einladung, solange der andere noch keinen Namen hat.
    var invitationTitle: String { title(ownSide: .white) { $0 == .white ? "dich" : "dein Gegenüber" } }

    /// Beide sollen wissen, wer Hilfe hat, denn am anderen Gerät sieht man sie nicht. `nil`, wenn es keine gibt.
    func note(partner: String?, limit: Int?) -> String? {
        // Die Zahl bleibt bei ihrem Wort, wenn der Satz umbricht.
        let counts = limit.map { [HelpText.hints($0), HelpText.messages($0)].map { $0.replacing(" ", with: "\u{00A0}") } }
        let help = counts.map { "höchstens \($0[0]) und \($0[1]) von Jess" } ?? "Hilfe von Jess"
        return switch self {
        case .nobody: nil
        case .both: "Ihr habt beide \(help)."
        case .own: "Nur du hast \(help)."
        case .partner: "Nur \(partner ?? "dein Gegenüber") hat \(help)."
        }
    }
}

/// Tipps und Meldungen des Live-Coachs, wenn es davon nur eine bestimmte Zahl gibt.
enum HelpText {
    static let limits: [Int?] = [nil, 1, 2, 3, 5, 10]

    static func limit(_ count: Int?) -> String { count.map { "Je \($0)-mal" } ?? "Unbegrenzt" }
    static func hints(_ count: Int) -> String { count == 1 ? "1 Tipp" : "\(count) Tipps" }
    static func messages(_ count: Int) -> String { count == 1 ? "1 Meldung" : "\(count) Meldungen" }
    static func messagesLeft(_ count: Int) -> String { count == 0 ? "Keine Meldungen mehr" : "Noch \(messages(count))" }
    /// Über einer Meldung, die schon mitgezählt ist.
    static func messagesAfterThis(_ count: Int) -> String { count == 0 ? "letzte Meldung" : "danach noch \(count)" }
}

extension ReadAloud {
    /// `offered`: was in dieser Partie zur Wahl steht. Gibt es nur eins davon, klänge „nur“ falsch.
    func title(of offered: ReadAloud = .all) -> String {
        switch self {
        case []: "Nichts"
        case .coach: offered == .coach ? "Jess" : "Nur Jess"
        case .moves: offered == .moves ? "Züge" : "Nur Züge"
        default: "Züge und Jess"
        }
    }
}

extension Notice {
    static func liveCoach(_ isOn: Bool) -> Notice {
        Notice(text: isOn ? "Live-Coach an" : "Live-Coach aus", symbol: "text.bubble")
    }

    static func liveCoach(_ audience: CoachAudience, ownSide: Side, name: (Side) -> String) -> Notice {
        switch audience {
        case .nobody: .liveCoach(false)
        case .both: Notice(text: "Live-Coach für beide", symbol: "text.bubble")
        case .own: Notice(text: "Live-Coach nur für \(name(ownSide))", symbol: "text.bubble")
        case .partner: Notice(text: "Live-Coach nur für \(name(ownSide.opposite))", symbol: "text.bubble")
        }
    }

    static func readAloud(_ choice: ReadAloud, of offered: ReadAloud) -> Notice {
        guard !choice.isEmpty else { return Notice(text: "Ansagen aus", symbol: "speaker.slash") }
        return Notice(text: "Ansagen: \(choice.title(of: offered).replacing("Nur ", with: "nur "))", symbol: "speaker.wave.2")
    }

    static func refusal(_ refusal: MoveRefusal, isForFarSide: Bool = false) -> Notice {
        Notice(text: refusal.title, detail: refusal.reason, symbol: "crown", isForFarSide: isForFarSide)
    }
    static func boardTurns(_ isOn: Bool) -> Notice { Notice(text: isOn ? "Brett dreht sich mit" : "Brett bleibt liegen", symbol: "arrow.up.arrow.down") }

    /// `toComputer`: die Seite, die er übernimmt. `nil`, wenn ab jetzt zwei Menschen spielen.
    static func handover(toComputer side: Side?) -> Notice {
        guard let side else { return Notice(text: "Ihr spielt jetzt zu zweit", symbol: "person.2") }
        return Notice(text: "Computer spielt jetzt \(side.title)", symbol: GameKind.computer.symbol)
    }

    static var playsApart: Notice { Notice(text: "Jeder spielt am eigenen Gerät", symbol: ContactNote.Offer.apart.symbol) }
    static func movesElsewhere(_ device: String) -> Notice { Notice(text: "Gezogen wird gerade auf \(device)", symbol: ContactNote.Offer.apart.symbol) }
    static func partnerReturned(_ text: String) -> Notice { Notice(text: text, symbol: "person.2") }

    // Nimmt er an, sagt das Ergebnis alles.
    static var drawOffered: Notice { Notice(text: "Du bietest Remis an", symbol: GameExit.Kind.draw.symbol) }
    static var drawDeclined: Notice { Notice(text: "Dein Gegner lehnt ab", detail: "Er steht besser und spielt weiter.", symbol: GameExit.Kind.draw.symbol) }
    static var drawUnanswered: Notice { Notice(text: "Dein Gegner antwortet nicht", detail: "Biete später noch einmal Remis an.", symbol: GameExit.Kind.draw.symbol) }
}

extension GameExit.Kind {
    var symbol: String {
        switch self {
        case .later: "pause"
        case .draw: "equal"
        case .resign: "flag"
        case .abort: "xmark"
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

    var detail: String {
        switch self {
        case .instant: "Kaum Wartezeit nach deinem Zug"
        case .natural: "Mal schneller, mal langsamer, je nach Stellung"
        case .relaxed: "Wie natürlich, nur doppelt so lang"
        }
    }

    /// Setzt einen Satz über den Gegner fort.
    fileprivate var phrase: String {
        switch self {
        case .instant: "zieht sofort"
        case .natural: "denkt mal länger nach"
        case .relaxed: "lässt sich viel Zeit"
        }
    }
}

/// Vorn steht, wie der Gegner spielt. Die Engine dahinter nennen erst die Erklärungen.
extension OpponentChoice.Engine {
    var title: String {
        switch self {
        case .maia: "Menschlicher"
        case .stockfish: "Exakter"
        }
    }

    private var name: String {
        switch self {
        case .maia: "Maia 3"
        case .stockfish: "Stockfish"
        }
    }

    func detail(_ pace: OpponentPace) -> String {
        switch self {
        case .maia: "Macht Fehler wie ein Mensch und \(pace.phrase), mit \(name)."
        case .stockfish: "Rechnet wie eine Maschine und \(pace.phrase), mit \(name)."
        }
    }

    /// Kurz genug für eine Zeile im Menü.
    var menuTitle: String { "\(title), mit \(name)" }
}

extension OpponentConfig {
    /// Die Stärke in Worten, wie über dem Regler. Allein klingt „Hobbyspieler“ nach einem Menschen, daneben muss der Computer erkennbar sein.
    var title: String { StrengthLevel(elo: elo).title }

    var strength: String { title + (elo.map { ", Elo \($0)" } ?? "") }

    var elo: Int? {
        switch self {
        case .maia(_, let elo): elo
        case .stockfish(let elo): elo
        }
    }

    var engine: String {
        switch self {
        case .maia(let model, _): "Maia 3, Modell „\(model.title)“"
        case .stockfish: "Stockfish"
        }
    }
}

extension GameRecord {
    /// Wo die Partie steht und gegen wen.
    var progress: String {
        let move = "Zug \(moves.count / 2 + 1)"
        if opponent != nil { return "\(move) gegen Computer" }
        return remoteName.map { "\(move) gegen \($0)" } ?? "\(move) zu zweit"
    }

    /// So heißt die Partie in Listen. Woher sie kommt, zeigt `GameMark`.
    var title: String { remoteName ?? opponent?.title ?? (names == nil ? "Zu zweit" : "\(name(of: .white)) gegen \(name(of: .black))") }

    var kind: GameKind { online != nil ? .online : opponent != nil ? .computer : nearby != nil ? .twoDevices : .twoPlayer }

    /// `GameMark` in Worten, für VoiceOver. `nil`, wo es schon der Titel sagt.
    var spokenMark: String? {
        if isImported { return "vom Brett importiert" }
        return switch kind {
        case .computer: "Computer"
        case .online: "online"
        case .twoPlayer, .twoDevices: names == nil && remoteName == nil ? nil : "zu zweit"
        }
    }

    /// Zu zweit schauen beide auf denselben Bildschirm.
    var neutralResult: String? { outcome.map { $0.winner.map { "\(name(of: $0)) gewinnt" } ?? "Remis" } }
}

extension ChessPlatform {
    var title: String {
        switch self {
        case .lichess: "Lichess"
        case .chessCom: "Chess.com"
        }
    }
}

extension LichessAccount.Problem {
    var text: String {
        switch self {
        case .signInFailed: "Anmeldung hat nicht geklappt. Versuch es noch einmal."
        case .rejected: "Lichess hat die Anmeldung beendet. Melde dich neu an."
        case .neededToResume: "Melde dich bei Lichess an, um weiterzuspielen."
        }
    }
}

extension OnlineLobby.Wait {
    var text: String {
        switch self {
        case .stranger: "Gegner wird gesucht"
        case .friend(let name): "Warten auf \(name)"
        case .invitation(nil): "Der Link wird erstellt"
        case .invitation: "Warten auf deinen Gegner"
        case .start: "Die Partie beginnt gleich"
        }
    }

    var detail: String {
        if case .invitation(_?) = self { "Der Link gilt eine Stunde. Gehst du zurück, verfällt er." } else { "Lass die App offen." }
    }

    var link: URL? { if case .invitation(let link) = self { link } else { nil } }
}

extension OnlineLobby.Notice {
    var text: String {
        switch self {
        case .declined(let name, let reason): (["\(name) hat abgelehnt."] + [Self.wish(reason)].compactMap(\.self)).joined(separator: " ")
        case .unanswered(let name): "\(name) hat nicht geantwortet."
        case .expired: "Niemand hat den Link angenommen. Erstell einen neuen."
        case .refused(let name): "Lichess konnte „\(name)“ nicht herausfordern. Stimmt der Name?"
        case .offline: "Keine Verbindung zu Lichess."
        case .signedOut: "Lichess hat die Anmeldung beendet. Melde dich neu an."
        case .rateLimited: "Lichess bittet um eine Pause. Versuch es in einer Minute noch einmal."
        case .failed: "Das hat nicht geklappt. Versuch es noch einmal."
        }
    }

    /// Übersetzt den Grund, den man bei Lichess zum Ablehnen auswählen kann.
    private static func wish(_ reason: String?) -> String? {
        switch reason?.lowercased() {
        case "later": "Gerade passt es nicht."
        case "toofast": "Die Bedenkzeit war zu kurz."
        case "tooslow": "Die Bedenkzeit war zu lang."
        case "timecontrol": "Eine andere Bedenkzeit wäre lieber."
        case "rated": "Eine gewertete Partie wäre lieber."
        case "casual": "Eine ungewertete Partie wäre lieber."
        default: nil
        }
    }
}

extension LichessChallenge {
    var name: String { challenger?.name ?? "Gast" }
    var title: String { rematchOf == nil ? "\(name) fordert dich heraus" : "\(name) möchte eine Revanche" }

    var detail: String {
        let control = TimeControl(minutes: (clockLimit ?? 0) / 60, increment: clockIncrement)
        return "\(Optional(control).title), \(isRated ? "gewertet" : "ungewertet")"
    }
}

extension RemoteOffer {
    func text(from name: String) -> String {
        switch self {
        case .draw: "\(name) bietet Remis an"
        case .takeback: "\(name) möchte einen Zug zurücknehmen"
        case .rematch: "\(name) möchte eine Revanche"
        }
    }

    /// Was du gerade vorgeschlagen hast.
    var confirmation: String {
        switch self {
        case .draw: "Du hast Remis angeboten."
        case .takeback: "Du hast darum gebeten, einen Zug zurückzunehmen."
        case .rematch: "Du hast eine Revanche vorgeschlagen."
        }
    }
}

extension NearbyPlay.Problem {
    var title: String {
        switch self {
        case .differentVersion: "Eure Apps passen nicht zusammen"
        case .notAllowed: "Die App darf das andere Gerät nicht suchen"
        }
    }

    var text: String {
        switch self {
        case .differentVersion: "Auf einem der beiden Geräte ist die App älter. Aktualisiert sie auf beiden."
        case .notAllowed: "Erlaube ihr in den Einstellungen den Zugriff auf das lokale Netzwerk."
        }
    }
}

extension NearbyInvitation.Problem {
    var title: String {
        switch self {
        case .notAnInvitation: "Das ist keine Einladung"
        case .differentVersion: NearbyPlay.Problem.differentVersion.title
        }
    }

    var text: String {
        switch self {
        case .notAnInvitation: "Scanne den Code, den das andere Gerät unter „Einladen“ zeigt."
        case .differentVersion: NearbyPlay.Problem.differentVersion.text
        }
    }
}

extension OnlinePlay.Problem {
    var text: String {
        switch self {
        case .moveRejected: "Lichess hat den Zug nicht angenommen."
        case .actionFailed: "Das kam bei Lichess nicht an. Versuch es noch einmal."
        case .signedOut: "Lichess hat die Anmeldung beendet. Melde dich in deinem Profil neu an."
        case .notPlayable: "Diese Partie lässt sich hier nicht weiterspielen. Öffne sie bei Lichess."
        }
    }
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

    /// Woran du dich selbst erkennst.
    var ownPlay: String {
        switch self {
        case .beginner: "Du kennst die Regeln, übersiehst aber noch oft, dass eine Figur angegriffen ist."
        case .casual: "Du kennst die Grundideen, übersiehst aber noch einiges."
        case .hobby: "Du spielst solide und nutzt grobe Fehler aus."
        case .club: "Du planst voraus und nutzt auch kleine Fehler aus."
        case .tournament, .grandmaster, .unlimited: "Du machst selten Fehler und hältst auch in Turnieren mit."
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

extension OpponentChoice {
    /// Sagt an, dass der Gegner nach dem Wechsel der Engine anders spielt als gewünscht.
    var adjustmentText: String? {
        switch adjustment {
        case .stronger(let elo): "„\(engine.title)“ geht erst ab Elo \(elo). Dein Gegner wird dadurch stärker."
        case .weaker(let elo): "„\(engine.title)“ geht nur bis Elo \(elo). Dein Gegner wird dadurch schwächer."
        case nil: nil
        }
    }
}

extension OpponentChoice {
    /// Wenn `isTooStrong` gilt.
    var tooStrongText: String {
        "„\(engine.title)“ ist auch auf der leichtesten Stufe stärker, als du gewählt hast. „\(Engine.maia.title)“ passt besser."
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
        case .small: "In der App enthalten und am schnellsten."
        case .medium: "Trifft menschliche Züge besser als das kleine Modell."
        case .large: "Am menschlichsten, braucht pro Zug etwas länger."
        }
    }
}
