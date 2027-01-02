import SwiftUI

/// Querformat: das Brett, so groß es geht, daneben, was hochkant darüber und darunter liegt. Die Kopfleiste nähme dem Brett quer zu viel
/// Höhe, deshalb steht auch sie in der Spalte daneben.
struct BesideBoard<Board: View, Column: View>: View {
    /// Links beginnt das Auge, also steht dort, worauf es ankommt: das Brett, auf dem man zieht, oder der Text, wenn das echte Brett daneben liegt.
    var startsWithText: Bool
    /// Bekommt die Seite des flachen Bretts und die Breite, die es in 3D haben darf.
    @ViewBuilder var board: (_ side: CGFloat, _ tableWidth: CGFloat) -> Board
    @ViewBuilder var column: Column

    private static var gap: CGFloat { 24 }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            // Bei sehr großer Schrift braucht der Text mehr Breite, als neben dem größten Brett bleibt.
            let side = min(proxy.size.height, (proxy.size.width - Self.gap) * (typeSize.isAccessibilitySize ? 0.44 : 0.54))
            // Kein `HStack`: Beim Seitenwechsel soll das Brett dasselbe bleiben und hinüberfahren. Der Text führe ihm entgegen, deshalb blendet er.
            ZStack {
                // In 3D ragt es zu beiden Seiten ein wenig in den Abstand hinein.
                board(side, side + Self.gap).frame(width: side, height: side)
                    .frame(maxWidth: .infinity, alignment: startsWithText ? .trailing : .leading)
                column
                    .frame(width: max(0, proxy.size.width - side - Self.gap), height: proxy.size.height, alignment: .top)
                    .frame(maxWidth: .infinity, alignment: startsWithText ? .leading : .trailing)
                    .id(startsWithText)
                    .transition(.rearranged)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(reduceMotion ? nil : .rearrange, value: startsWithText)
        }
        // Auf Geräten mit Kamera im Display kommt der sichere Rand noch dazu.
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}
