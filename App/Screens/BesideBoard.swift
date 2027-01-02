import SwiftUI

/// Querformat: links das Brett, so groß es geht, daneben, was hochkant darüber und darunter liegt. Die Kopfleiste nähme dem Brett quer zu viel
/// Höhe, deshalb steht auch sie in der Spalte daneben.
struct BesideBoard<Board: View, Column: View>: View {
    /// Bekommt die Seite des flachen Bretts und die Breite, die es in 3D haben darf.
    @ViewBuilder var board: (_ side: CGFloat, _ tableWidth: CGFloat) -> Board
    @ViewBuilder var column: Column

    private static var gap: CGFloat { 24 }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            // Bei sehr großer Schrift braucht der Text mehr Breite, als neben dem größten Brett bleibt.
            let side = min(proxy.size.height, (proxy.size.width - Self.gap) * (typeSize.isAccessibilitySize ? 0.44 : 0.54))
            HStack(spacing: Self.gap) {
                // In 3D ragt es zu beiden Seiten ein wenig in den Abstand hinein.
                board(side, side + Self.gap).frame(width: side, height: side)
                column.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Auf Geräten mit Kamera im Display kommt der sichere Rand noch dazu.
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}
