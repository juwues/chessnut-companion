import PlaySession
import SwiftUI

/// Woher eine Partie kommt und gegen wen sie ging, vorn in ihrer Zeile. Dieselben Symbole wie auf den Wegen zu einer neuen Partie
/// und beim Laden, alle im selben Stil.
struct GameMark: View {
    static let size: CGFloat = 30

    var record: GameRecord

    @ScaledMetric(relativeTo: .body) private var size = GameMark.size
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        symbol
            .font(.system(size: size * 0.67))
            .foregroundStyle(Color.inkMuted)
            // Über dem Text beginnt es bündig mit ihm, davor stehen alle Symbole mittig untereinander.
            .frame(width: typeSize.isAccessibilitySize ? nil : size, height: size)
            .accessibilityHidden(true)
    }

    /// Vom Brett importierte tragen dasselbe Symbol wie der Weg „Importieren“.
    private var symbol: Image { record.isImported ? Image(.physicalBoard) : Image(systemName: record.kind.symbol) }
}

extension ChessPlatform {
    /// Das Logo, einfarbig wie die Symbole ringsum. Nur wo die Plattform selbst gemeint ist: Es ist ihre Marke, siehe THIRD_PARTY.md.
    var icon: ImageResource {
        switch self {
        case .lichess: .lichess
        case .chessCom: .chessCom
        }
    }
}

/// Trennt Partien untereinander und beginnt dort, wo der Text beginnt.
struct GameDivider: View {
    var showsMark = true

    @ScaledMetric(relativeTo: .body) private var markSize = GameMark.size
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Divider().overlay(Color.hairline).padding(.leading, showsMark && !typeSize.isAccessibilitySize ? 16 + markSize + 12 : 16)
    }
}
