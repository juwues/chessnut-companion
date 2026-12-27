import PlaySession
import SwiftUI

/// Woher eine Partie kommt und gegen wen sie ging, vorn in ihrer Zeile. Dieselben Symbole wie auf den Wegen zu einer neuen Partie;
/// was vom Brett geladen wurde, trägt das Brett selbst als Miniatur.
struct GameMark: View {
    static let size: CGFloat = 30

    var record: GameRecord

    @ScaledMetric(relativeTo: .body) private var size = GameMark.size

    var body: some View {
        Group {
            if record.isImported {
                BoardMiniature()
            } else {
                Image(systemName: record.kind.symbol).resizable().scaledToFit().foregroundStyle(Color.inkMuted).padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Vier mal vier Felder im Holzrahmen: klein genug für eine Zeile und noch als Brett zu erkennen.
struct BoardMiniature: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Canvas { context, size in
                let field = size.width / 4
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.lightSquare))
                for row in 0..<4 {
                    for column in 0..<4 where !(row + column).isMultiple(of: 2) {
                        context.fill(Path(CGRect(x: CGFloat(column) * field, y: CGFloat(row) * field, width: field, height: field)), with: .color(.darkSquare))
                    }
                }
            }
            .clipShape(.rect(cornerRadius: side * 0.06))
            .padding(side * 0.1)
            .background {
                RoundedRectangle(cornerRadius: side * 0.22, style: .continuous).fill(BoardFrame.wood).strokeBorder(BoardFrame.edge, lineWidth: 1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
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
