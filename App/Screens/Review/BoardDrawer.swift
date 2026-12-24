import ChessDomain
import PlaySession
import SwiftUI

/// Brett oben, Text darunter auf einer Karte, die sich hochziehen lässt wie in Apples Karten-App.
///
/// Alles ist ein einziger Scrollbereich: Die ersten Punkte schieben die Karte über das Brett, danach rollt der Text.
/// So braucht es keine eigene Geste, und VoiceOver, Tastatur und Schwung verhalten sich wie überall.
struct BoardDrawer<Board: View, Content: View>: View {
    /// Ohne Brett füllt die Karte den Bildschirm.
    var showsBoard = true
    /// Bleiben im Ausschnitt, wenn die Karte oben ist. Das wichtigste Feld zuerst.
    var focus: [Square]
    var bottom: Side
    /// Wechselt er, beginnt der Text wieder oben. Die Karte bleibt, wo der Nutzer sie hingezogen hat.
    var page: AnyHashable?
    /// Wechselt er auf einen Wert, fährt die Karte hoch, damit die neue Antwort lesbar ist.
    var answer: AnyHashable?
    @ViewBuilder var board: Board
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var gap: CGFloat { 8 }
    private static var lip: CGFloat { 28 }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width * 0.76, proxy.size.height * 0.56, 420)
            let stage = showsBoard ? side + 2 * Self.gap : 0
            // Bei sehr großer Schrift zählt jede Zeile, dann darf das Brett ganz weichen.
            let strip = !showsBoard || typeSize.isAccessibilitySize ? 0 : side * 3.5 / 8 + 2 * Self.gap
            let travel = stage - strip
            let height = max(strip, stage - offset)
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: stage)
                        VStack(alignment: .leading, spacing: 16) { content }
                            .padding(.horizontal, 16)
                            .padding(.top, Self.lip)
                            .padding(.bottom, 16)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height - strip, alignment: .topLeading)
                            .background(Color.ground)
                            .overlay(alignment: .top) { if showsBoard { grip(isRaised: offset > travel / 2, travel: travel) } }
                    }
                }
                .scrollPosition($position)
                .scrollTargetBehavior(DrawerSnap(travel: travel))
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
                .onScrollPhaseChange { _, phase in
                    // Fängt auf, was ohne Schwung zwischen beiden Lagen stehen bleibt.
                    if phase == .idle, offset > 1, offset < travel - 1 { scroll(to: offset > travel / 2 ? travel : 0) }
                }
                VStack(spacing: 0) {
                    window(side: side, height: height - 2 * Self.gap)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, height))
                        .background(Color.stage.ignoresSafeArea(edges: .top))
                    lip
                }
                // Wischen auf dem Brett bewegt die Karte.
                .allowsHitTesting(false)
            }
            .onChange(of: page) { scroll(to: offset > travel / 2 ? travel : 0) }
            .onChange(of: answer) { _, new in if new != nil, offset < travel { scroll(to: travel) } }
        }
        // Unter der Leiste am unteren Rand geht die Karte weiter.
        .background(Color.ground.ignoresSafeArea())
    }

    private func scroll(to y: CGFloat) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { position.scrollTo(y: y) }
    }

    @ViewBuilder private func window(side: CGFloat, height: CGFloat) -> some View {
        let height = max(0, height)
        let window = BoardWindow(side: side, height: height, around: focus, bottom: bottom)
        board
            .frame(width: side, height: side)
            .scaleEffect(window.scale, anchor: .top)
            .offset(y: -window.top)
            .frame(width: side * window.scale, height: min(side * window.scale, height), alignment: .top)
            .clipShape(.rect(cornerRadius: 6))
            .opacity(showsBoard ? 1 : 0)
            .accessibilityHidden(!showsBoard || height < side / 8)
    }

    /// Obere Kante der Karte. Sie liegt über dem Text, der darunter verschwindet.
    private var lip: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
        return shape
            .fill(Color.ground)
            .frame(height: Self.lip)
            .overlay {
                Capsule().fill(Color.outline).frame(width: 36, height: 5).opacity(showsBoard ? 0.7 : 0)
            }
            .background(alignment: .top) { Color.stage.frame(height: 22) }
            // Der Text soll unter der Kante auslaufen, nicht abgeschnitten wirken.
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 10).offset(y: 10)
            }
    }

    private func grip(isRaised: Bool, travel: CGFloat) -> some View {
        Button { scroll(to: isRaised ? 0 : travel) } label: { Color.clear.frame(maxWidth: .infinity).frame(height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(isRaised ? "Ganzes Brett zeigen" : "Mehr Platz zum Lesen")
            .accessibilityIdentifier("karte")
    }
}

/// Lässt die Karte nur ganz unten oder ganz oben zur Ruhe kommen. Weiter unten rollt der Text frei.
private struct DrawerSnap: ScrollTargetBehavior {
    var travel: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let y = target.rect.minY
        guard y > 0, y < travel else { return }
        target.rect.origin.y = y > travel / 2 ? travel : 0
    }
}
