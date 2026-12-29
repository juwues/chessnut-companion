import Foundation

/// Das Schema, unter dem iOS diese App öffnet: für den QR-Code einer Partie an zwei Geräten und den Rücksprung von Lichess.
public enum AppLink {
    /// Aus der Info.plist, dort ist es die Kennung der App. Zwei Fassungen auf einem Gerät öffnen so nie die jeweils andere.
    public static let scheme = scheme(in: Bundle.main.infoDictionary)

    static func scheme(in info: [String: Any]?) -> String {
        let types = info?["CFBundleURLTypes"] as? [[String: Any]]
        let schemes = types?.first?["CFBundleURLSchemes"] as? [String]
        // Ohne App drumherum, also in Tests, gilt die Kennung aus Config/App.xcconfig.
        return schemes?.first?.lowercased() ?? "io.github.juwues.chessnutcompanion"
    }
}
