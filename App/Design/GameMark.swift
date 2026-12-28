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
        Image(systemName: record.markSymbol)
            .font(.system(size: size * 0.67))
            .foregroundStyle(Color.inkMuted)
            // Über dem Text beginnt es bündig mit ihm, davor stehen alle Symbole mittig untereinander.
            .frame(width: typeSize.isAccessibilitySize ? nil : size, height: size)
            .accessibilityHidden(true)
    }
}

/// Eine unterbrochene Partie geht beim Antippen weiter, statt die Auswertung zu öffnen.
struct ResumeMark: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.action)
            .frame(width: 32, height: 32)
            .background(Color.action.opacity(0.14), in: .circle)
            .accessibilityHidden(true)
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
