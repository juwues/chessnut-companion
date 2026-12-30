/// Aussehen der flachen Bretter in der App.
public enum BoardStyle: String, Codable, CaseIterable, Sendable {
    case green, walnut, slate, bogOak

    /// Gehört zum Zusatzpaket.
    public var isInPackage: Bool { self != .green }

    /// Was davon ohne das Paket zu sehen ist. Die Wahl selbst bleibt gemerkt.
    public func shown(isUnlocked: Bool) -> BoardStyle { isUnlocked || !isInPackage ? self : .green }
}
