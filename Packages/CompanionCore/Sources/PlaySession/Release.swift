import Foundation

/// Versionsnummer, wie sie der App Store zeigt. „0.2“ und „0.2.0“ sind dieselbe.
public struct AppVersion: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    private var parts: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? -1 }
        guard parts.count <= 3, parts.allSatisfy({ $0 >= 0 }) else { return nil }
        self.parts = parts + Array(repeating: 0, count: 3 - parts.count)
    }

    public init(_ major: Int, _ minor: Int, _ patch: Int = 0) { parts = [major, minor, patch] }

    public static func < (one: AppVersion, other: AppVersion) -> Bool { one.parts.lexicographicallyPrecedes(other.parts) }

    public var description: String { (parts.last == 0 ? Array(parts.dropLast()) : parts).map(String.init).joined(separator: ".") }
}

/// Was eine Version Neues bringt (P24). Dieselben Sätze taugen als Vorlage für den Text zur Version außerhalb der App.
public struct Release: Identifiable, Hashable, Sendable {
    /// Bestimmt in der App Bild, Zeichen und den Knopf, der direkt dorthin führt.
    public enum Feature: Hashable, Sendable { case film, boardIn3D, announcements }

    public struct Highlight: Hashable, Sendable {
        public var feature: Feature
        public var title: String
        public var text: String
    }

    public var version: AppVersion
    /// Das Wichtigste in wenigen Wörtern, auf der Startseite hinter „Neu:“. Fehlt es, bleibt die Version dort still.
    public var teaser: String?
    /// Höchstens drei, die wichtigste zuerst. Nur sie bekommt ein Bild.
    public var highlights: [Highlight] = []
    /// Kleineres und behobene Fehler, je ein Satz.
    public var others: [String] = []

    public var id: AppVersion { version }

    /// Was die Zeile auf der Startseite außer dem Wichtigsten verspricht.
    public var furtherNews: String? {
        switch highlights.count - 1 {
        case ..<1: nil
        case 1: "und eine weitere Neuerung"
        case 2: "und zwei weitere Neuerungen"
        case let count: "und \(count) weitere Neuerungen"
        }
    }
}

extension Release {
    /// Neueste zuerst. Wer `MARKETING_VERSION` in Config/App.xcconfig erhöht, trägt die Version hier ein.
    public static let all = [
        Release(
            version: AppVersion(0, 2),
            teaser: "deine Partie als Film",
            highlights: [
                Highlight(feature: .film, title: "Deine Partie als Film",
                          text: "Jede beendete Partie wird zum kurzen Video im Zeitraffer. Du findest es am Ende der Partie und später oben auf ihrer Seite."),
                Highlight(feature: .boardIn3D, title: "Das Brett steht in 3D",
                          text: "Spielst du am echten Brett, siehst du es in der App wie auf dem Tisch. Unter „Mehr“ zeigst du es wieder flach."),
                Highlight(feature: .announcements, title: "Züge ansagen lassen",
                          text: "Hör die Züge deines Gegners und die Hinweise vom Coach, ohne aufs Gerät zu schauen."),
            ],
            others: [
                "Unter „Beenden“ hebst du eine Partie für später auf, gibst auf oder bietest Remis an, jetzt auch dem Computer.",
                "An zwei iPhones siehst du jederzeit, ob die Verbindung steht. Zwischen einem und zwei Geräten wechselt ihr mitten in der Partie.",
                "Drehst du dein iPhone in der Partie, steht das Brett groß neben den Zügen und deinem Coach. Die Schachuhr bleibt am Bluetooth-Schachbrett.",
                "Geht ein Zug nicht, sagt die App, warum.",
                "Einladungen von Lichess erscheinen oben am Rand, solange die App offen ist.",
            ]
        ),
    ]
}

/// Merkt sich, was von den Neuerungen auf der Startseite schon gemeldet ist.
public struct ReleaseNews: Codable, Equatable, Sendable {
    /// An so vielen Tagen steht die Zeile dort, wenn niemand sie antippt oder ausblendet.
    static let dayLimit = 3

    /// Bis zu dieser Version ist alles gemeldet. `nil` nach einem Update von einer Fassung, die sich noch nichts gemerkt hat.
    private var settled: AppVersion?
    /// Version, deren Zeile zu sehen war, und an welchen Tagen.
    private var shown: AppVersion?
    private var days: [Date] = []
    /// Beim ersten Ausblenden steht dabei, wo man die Neuerungen wiederfindet.
    public private(set) var knowsPlace = false

    /// Wer die App gerade erst bekommt, für den ist nichts neu: `settled` ist dann die Version von heute.
    public init(settled: AppVersion?) { self.settled = settled }

    /// Was die Startseite meldet, höchstens eine Version, auch wenn man mehrere übersprungen hat.
    public func release(for installed: AppVersion, on date: Date = .now, in releases: [Release] = Release.all, calendar: Calendar = .current) -> Release? {
        let new = releases.filter { release in release.teaser != nil && release.version <= installed && settled.map { $0 < release.version } != false }
        guard let latest = new.max(by: { $0.version < $1.version }) else { return nil }
        let isOver = shown == latest.version && days.count >= Self.dayLimit && !days.contains { calendar.isDate($0, inSameDayAs: date) }
        return isOver ? nil : latest
    }

    /// Die Zeile war wirklich zu sehen.
    public mutating func saw(_ release: Release, on date: Date = .now, calendar: Calendar = .current) {
        if shown != release.version { (shown, days) = (release.version, []) }
        if !days.contains(where: { calendar.isDate($0, inSameDayAs: date) }) { days.append(date) }
    }

    /// Angesehen: Bis zur Version von heute ist alles gemeldet.
    public mutating func settle(_ installed: AppVersion) {
        if settled.map({ $0 < installed }) != false { settled = installed }
        (shown, days) = (nil, [])
    }

    /// Mit dem Kreuz ausgeblendet.
    public mutating func dismiss(_ installed: AppVersion) {
        settle(installed)
        knowsPlace = true
    }
}
