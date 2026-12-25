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
    /// Höhe des Ausschnitts in Reihen. Bleibt sie auf einer Seite gleich, rührt sich der Text nicht, wenn das Brett einen anderen Zug zeigt.
    var rows: Double
    var bottom: Side
    /// Wechselt er, beginnt der Text wieder oben. Die Karte bleibt, wo der Nutzer sie hingezogen hat.
    var page: AnyHashable?
    /// Lage einer neuen Antwort in `.drawerText`. Erscheint sie, fährt die Karte hoch, bis sie ganz zu lesen ist.
    var answer: CGRect?
    @ViewBuilder var board: Board
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    /// Ziel der Fahrt zu einer neuen Antwort. Sie beginnt erst, wenn der Inhalt so weit gewachsen ist, sonst endet sie zu früh.
    @State private var pending: CGFloat?
    /// Weiter lässt sich gerade nicht rollen.
    @State private var limit: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var gap: CGFloat { 8 }
    private static var lip: CGFloat { 28 }
    /// So weit läuft der Text unter der Kante aus. In Ruhe muss er darunter beginnen.
    private static var fade: CGFloat { 10 }

    /// Alles, worauf die Karte mit einer Fahrt reagiert. Zusammen, damit nicht zwei Fahrten zugleich starten.
    private struct Cue: Equatable {
        var page: AnyHashable?
        var answer: CGRect?
        var travel: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            // Auf kleinen iPhones muss unter dem Brett die erste Nachricht samt Antwortknopf Platz haben.
            let share = typeSize.isAccessibilitySize ? 0.34 : 0.48
            let side = min(proxy.size.width * 0.76, proxy.size.height * share, 420) - 2 * BoardFrame.rim
            let around = 2 * (BoardFrame.rim + Self.gap)
            let stage = showsBoard ? side + around : 0
            // Bei sehr großer Schrift zählt jede Zeile, dann darf das Brett ganz weichen.
            let strip = !showsBoard || typeSize.isAccessibilitySize ? 0 : side * rows / 8 + around
            let travel = stage - strip
            let height = max(strip, stage - offset)
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: stage)
                        VStack(alignment: .leading, spacing: 16) { content }
                            .padding(.horizontal, 16)
                            .padding(.top, Self.lip + Self.fade)
                            .padding(.bottom, 16)
                            .coordinateSpace(.drawerText)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height - strip, alignment: .topLeading)
                            .background(Color.ground)
                            .overlay(alignment: .top) { if showsBoard { grip(isRaised: offset > travel / 2, travel: travel) } }
                    }
                }
                .scrollPosition($position)
                .scrollTargetBehavior(DrawerSnap(travel: travel))
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
                .onScrollPhaseChange { last, phase in
                    // Fängt auf, was ohne Schwung zwischen beiden Lagen stehen bleibt. Eigene Fahrten bleiben ungestört.
                    if phase == .idle, last != .animating, offset > 1, offset < travel - 1 { scroll(to: offset > travel / 2 ? travel : 0) }
                    // Wer selbst wischt, bestimmt die Lage.
                    if phase == .interacting { pending = nil }
                }
                .onScrollGeometryChange(for: CGFloat.self) {
                    $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.containerSize.height
                } action: {
                    limit = $1
                    startPending()
                }
                VStack(spacing: 0) {
                    window(side: side, height: height - around)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, height))
                        .background((showsBoard ? Color.stage : .ground).ignoresSafeArea(edges: .top))
                    lip
                }
                // Ist das Brett nur als Ausschnitt zu sehen, wandert er mit der Seite zum nächsten Zug.
                .animation(reduceMotion ? nil : .page, value: focus)
                // Wischen auf dem Brett bewegt die Karte.
                .allowsHitTesting(false)
            }
            .onChange(of: Cue(page: page, answer: answer, travel: travel)) { old, new in
                let isRaised = old.travel > 0 && offset > old.travel / 2
                if new.page != old.page {
                    pending = nil
                    scroll(to: isRaised ? new.travel : 0)
                } else if let answer = new.answer, answer.height != old.answer?.height {
                    // Nur so weit wie nötig, aber nie über den Anfang der Antwort hinaus.
                    let end = answer.maxY + 12 - (proxy.size.height - strip)
                    pending = new.travel + max(0, min(answer.minY - Self.lip - Self.fade, end))
                    startPending()
                } else if new.travel != old.travel, isRaised {
                    // Der Ausschnitt wurde höher oder niedriger, der Text bleibt an der Kante stehen.
                    scroll(to: max(0, offset + new.travel - old.travel))
                }
            }
        }
        // Unter der Leiste am unteren Rand geht die Karte weiter.
        .background(Color.ground.ignoresSafeArea())
    }

    private func startPending() {
        guard let target = pending, limit >= target - 1 else { return }
        pending = nil
        // Der Scrollbereich darunter erfährt die neue Höhe erst nach diesem Durchlauf. Steht er schon am alten Ende,
        // endete die Fahrt sonst, bevor sie beginnt.
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            scroll(to: target)
        }
    }

    private func scroll(to y: CGFloat) {
        withAnimation(reduceMotion ? nil : .page) { position.scrollTo(y: y) }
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
            .boardFrame()
            // Bei sehr großer Schrift weicht das Brett ganz, dann soll kein leerer Rahmen stehen bleiben.
            .opacity(showsBoard ? min(1, height / 24) : 0)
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
            .background(alignment: .top) { if showsBoard { Color.stage.frame(height: 22) } }
            // Der Text soll unter der Kante auslaufen, nicht abgeschnitten wirken.
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Self.fade).offset(y: Self.fade)
            }
    }

    private func grip(isRaised: Bool, travel: CGFloat) -> some View {
        Button { scroll(to: isRaised ? 0 : travel) } label: { Color.clear.frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(isRaised ? "Ganzes Brett zeigen" : "Mehr Platz zum Lesen")
            .accessibilityIdentifier("karte")
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// Text auf der Karte, von ihrer Oberkante an.
    static var drawerText: NamedCoordinateSpace { .named("drawerText") }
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
