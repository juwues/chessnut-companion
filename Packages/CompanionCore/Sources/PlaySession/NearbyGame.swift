import ChessDomain
import Foundation

/// Was im QR-Code steht: woran sich beide iPhones finden und womit sie die Verbindung verschlüsseln. Gilt für genau eine Partie.
public struct NearbyInvitation: Codable, Hashable, Sendable {
    public enum Problem: Error { case notAnInvitation, differentVersion }

    /// Steigt, sobald sich ältere und neuere Fassungen der App nicht mehr verstehen.
    static let version = 1
    /// Trägt ein Code, der Coach und Tipps erlaubt. Ältere Fassungen kennen das nicht und sagen dann, dass sie nicht passen.
    private static let helpVersion = 2
    private static let host = "partie"

    /// Zufällig, denn im selben Netz sieht ihn jeder. Der Name des iPhones hätte dort nichts zu suchen.
    public let id: UUID
    public let key: Data
    /// Farbe des Einladenden.
    public let hostSide: Side
    /// Fehlt ohne Hilfe, wie bei Partien aus Fassungen, die sie noch nicht kannten.
    private let allowedHelp: CoachAudience?
    /// Wer Coach und Tipps verwenden darf, aus Sicht des Einladenden.
    public var help: CoachAudience { allowedHelp ?? .nobody }
    /// So viele Tipps und ebenso viele Meldungen des Live-Coachs bekommt jeder höchstens, der sie verwenden darf. `nil`: beliebig viele.
    public let helpLimit: Int?

    public init(hostSide: Side, help: CoachAudience = .nobody, helpLimit: Int? = nil) {
        id = UUID()
        key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        self.hostSide = hostSide
        allowedHelp = help == .nobody ? nil : help
        self.helpLimit = help == .nobody ? nil : helpLimit
    }

    /// Name, unter dem das einladende iPhone im Netz zu finden ist.
    public var serviceName: String { id.uuidString.lowercased() }

    /// Auch die Kamera-App versteht sie und öffnet damit diese App.
    public var url: URL { url(seeksHost: false) }

    /// `seeksHost`: Eine laufende Partie soll sich wieder auf zwei Geräte verteilen, und der Code steht auf dem, das einst beigetreten ist.
    /// Wer ihn scannt, nimmt den Platz des einladenden ein.
    public func url(seeksHost: Bool) -> URL {
        var parts = URLComponents()
        parts.scheme = AppLink.scheme
        parts.host = Self.host
        parts.queryItems = [
            URLQueryItem(name: "v", value: "\(allowedHelp == nil ? Self.version : Self.helpVersion)"),
            URLQueryItem(name: "i", value: serviceName),
            URLQueryItem(name: "k", value: key.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")),
            URLQueryItem(name: "f", value: hostSide.rawValue),
        ] + (allowedHelp.map { [URLQueryItem(name: "h", value: $0.rawValue)] } ?? []) + (helpLimit.map { [URLQueryItem(name: "m", value: "\($0)")] } ?? [])
            + (seeksHost ? [URLQueryItem(name: "p", value: "1")] : [])
        return parts.url!
    }

    public static func seeksHost(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "p" } == true
    }

    public init(url: URL) throws(Problem) {
        // Das Schema zählt nicht: Auf dem anderen Gerät kann eine Fassung der App mit anderer Kennung laufen.
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.host == Self.host else {
            throw .notAnInvitation
        }
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        guard let version = value("v").flatMap({ Int($0) }) else { throw .notAnInvitation }
        guard version == Self.version || version == Self.helpVersion else { throw .differentVersion }
        guard let id = value("i").flatMap({ UUID(uuidString: $0) }), let hostSide = value("f").flatMap({ Side(rawValue: $0) }),
              let text = value("k")?.replacing("-", with: "+").replacing("_", with: "/"),
              let key = Data(base64Encoded: text + String(repeating: "=", count: (4 - text.count % 4) % 4)), key.count == 32 else {
            throw .notAnInvitation
        }
        let help = value("h").flatMap { CoachAudience(rawValue: $0) }
        let limit = value("m").map { Int($0) ?? 0 }
        guard (help != nil) == (version == Self.helpVersion), limit.map({ $0 > 0 }) != false else { throw .notAnInvitation }
        self.id = id
        self.key = key
        self.hostSide = hostSide
        allowedHelp = help
        helpLimit = help == nil ? nil : limit
    }
}

/// Woran die App eine Partie zwischen zwei iPhones wiedererkennt, um sie nach einer Unterbrechung fortzusetzen.
public struct NearbyGame: Codable, Hashable, Sendable {
    public let invitation: NearbyInvitation
    /// Das einladende iPhone führt die Partie, bei Unklarheit gilt sein Stand.
    public let isHost: Bool
    /// `nil`, wenn der andere keinen Namen eingetragen hat.
    public let partnerName: String?
    /// So oft wurde etwas zurückgenommen. Ein Zug, der davor losgeschickt wurde, gilt danach nicht mehr.
    var takebacks = 0
    /// Fehlt, solange sie nie umgezogen ist, und bei Partien aus Fassungen, die das noch nicht kannten.
    private var seat: NearbySeat?
    /// Bis wohin beide sie kennen. Fehlt bei Partien aus Fassungen, die das noch nicht festhielten.
    var shared: NearbyMark?

    /// Wo gezogen wird, von diesem iPhone aus gesehen.
    public enum Place: Sendable {
        /// Jeder am eigenen Gerät.
        case apart
        /// Beide an diesem.
        case here
        /// Beide am anderen, hier schaut man zu.
        case there
    }

    public init(invitation: NearbyInvitation, isHost: Bool, partnerName: String?) {
        self.init(invitation: invitation, isHost: isHost, partnerName: partnerName, takebacks: 0, seat: NearbySeat())
    }

    init(invitation: NearbyInvitation, isHost: Bool, partnerName: String?, takebacks: Int, seat: NearbySeat) {
        self.invitation = invitation
        self.isHost = isHost
        self.partnerName = partnerName
        self.takebacks = takebacks
        self.seat = seat.moves == 0 ? nil : seat
    }

    /// Eine Partie, die bisher nur an diesem iPhone lag. Das andere kommt mit dem Code dazu.
    public init(inviting invitation: NearbyInvitation, partnerName: String?) {
        self.init(invitation: invitation, isHost: true, partnerName: partnerName, takebacks: 0, seat: NearbySeat(place: .host, moves: 1))
    }

    var currentSeat: NearbySeat { seat ?? NearbySeat() }
    public var place: Place { currentSeat.place.map { ($0 == .host) == isHost ? .here : .there } ?? .apart }

    /// Eigene Farbe.
    public var side: Side { isHost ? invitation.hostSide : invitation.hostSide.opposite }
    /// Wer Coach und Tipps verwenden darf, aus Sicht dieses iPhones.
    public var help: CoachAudience { isHost ? invitation.help : invitation.help.mirrored }
}

/// Was sich die beiden iPhones schicken. `hello` muss jede künftige Fassung lesen können, sonst bleibt der Hinweis auf die Version aus.
enum NearbyMessage: Codable, Equatable {
    /// `seat`: wo die Partie zuletzt lag, `nil` aus Fassungen, in denen sie nicht umziehen kann.
    /// `claim`: der eigene Stand, wenn hier inzwischen gezogen worden sein kann.
    case hello(version: Int, name: String?, seat: NearbySeat? = nil, claim: NearbyState? = nil)
    /// Von dem iPhone, das die Partie führt, immer der ganze Stand. So schadet es nicht, wenn etwas verloren geht oder doppelt ankommt.
    case state(NearbyState)
    /// Der Stand mit dieser Nummer ist angekommen.
    case seen(Int)
    case move(ChessMove, ply: Int, takebacks: Int)
    case ask(RemoteOffer)
    case answer(RemoteOffer, isAccepted: Bool)
    case resign
    /// Die Revanche ist angenommen und bekommt ihre eigene Verbindung.
    case next(NearbyInvitation)
    case ping
    /// Das zuschauende iPhone möchte, dass wieder jeder am eigenen Gerät spielt.
    case split
    /// Welcher von zwei Ständen gilt. Es entscheidet das einladende iPhone, das andere bittet darum.
    case choose(keepsHost: Bool)
    /// Verlässt die App oder die Partie. Ältere Fassungen überlesen das und bemerken nur, dass die Verbindung endet.
    case away
}

struct NearbyState: Codable, Equatable {
    struct Proposal: Codable, Equatable {
        var offer: RemoteOffer
        var side: Side
    }

    var number: Int
    var moves: [ChessMove]
    var takebacks: Int
    var outcome: GameOutcome?
    var proposal: Proposal?
    var seat: NearbySeat?
    /// Nur, wenn sie nicht in der Grundstellung begann.
    var startFEN: String?
    /// Nur in der Begrüßung: bis wohin aus Sicht des Absenders beide die Partie kennen.
    var shared: NearbyMark?

    var mark: NearbyMark { NearbyMark(moves: moves.count, takebacks: takebacks) }

    /// `nil`, wenn sich die Züge nicht spielen lassen.
    var game: ChessGame? {
        var game = try? ChessGame(startFEN: startFEN ?? ChessGame.standardFEN, moves: moves)
        game?.settle(outcome)
        return game
    }
}
