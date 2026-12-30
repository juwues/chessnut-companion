import ChessDomain
import PlaySession
import SwiftUI
import UIKit

/// Brett oben, Text darunter auf einer Karte, die sich hochziehen lässt wie in Apples Karten-App.
/// Das Brett liegt dahinter wie ein Gegenstand: Die Karte verdeckt es, es wird nie beschnitten.
///
/// Alles ist ein einziger Scrollbereich: Die ersten Punkte schieben die Karte über das Brett, danach rollt der Text.
/// So braucht es keine eigene Geste, und VoiceOver, Tastatur und Schwung verhalten sich wie überall.
struct BoardDrawer<Board: View, Content: View>: View {
    /// Ohne Brett füllt die Karte den Bildschirm.
    var showsBoard = true
    /// Bleiben sichtbar, wenn die Karte oben ist. Das wichtigste Feld zuerst.
    var focus: [Square]
    /// So viele Reihen lässt die Karte oben frei. Bleiben es auf einer Seite gleich viele, rührt sich der Text nicht, wenn das Brett einen anderen Zug zeigt.
    var rows: Double
    var bottom: Side
    /// Wechselt er, beginnt der Text wieder oben. Die Karte bleibt, wo der Nutzer sie hingezogen hat.
    var page: AnyHashable?
    /// Lage einer neuen Antwort in `.drawerText`. Erscheint sie, fährt die Karte hoch, bis sie ganz zu lesen ist.
    var answer: CGRect?
    /// Auf dem Brett darf gezogen werden, solange die Karte unten liegt. Eine neue Seite legt sie deshalb ab.
    var isPlayable = false
    /// Gezogen wird am echten Brett. Das auf dem Bildschirm wird kleiner, damit die Anweisung und der Weg zurück ohne Rollen zu sehen sind.
    var isAtBoard = false
    @ViewBuilder var board: Board
    @ViewBuilder var content: Content

    /// So viel braucht der Text einer Seite: Überschrift, auch zweizeilig, die erste Nachricht und die Knöpfe darunter.
    @ScaledMetric(relativeTo: .body) private var textHeight: CGFloat = 330
    @ScaledMetric(relativeTo: .headline) private var instructionHeight: CGFloat = 60
    @State private var offset: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var standPosition = ScrollPosition(y: Self.lead)
    /// Ziel der Fahrt zu einer neuen Antwort. Sie beginnt erst, wenn der Inhalt so weit gewachsen ist, sonst endet sie zu früh.
    @State private var pending: CGFloat?
    @State private var extent = ScrollExtent()
    /// Freie Höhe über der Karte, nach der sich die Länge des Inhalts richtet. Wird sie größer, erst wenn die Karte steht.
    @State private var settledStrip: CGFloat = 0
    @State private var isMoving = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static var gap: CGFloat { 8 }
    private static var lip: CGFloat { 28 }
    private static var corner: CGFloat { 22 }
    /// So weit läuft der Text unter der Kante aus. In Ruhe muss er darunter beginnen.
    private static var fade: CGFloat { 10 }
    /// So weit reicht die Unschärfe der Kopfleiste sichtbar unter sie. Die oberste Reihe, die zu sehen sein muss, beginnt darunter.
    private static var haze: CGFloat { 16 }

    /// Alles, worauf die Karte mit einer Fahrt reagiert. Zusammen, damit nicht zwei Fahrten zugleich starten.
    private struct Cue: Equatable {
        var page: AnyHashable?
        var answer: CGRect?
        var travel: CGFloat
        var strip: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            // Auf kleinen iPhones muss unter dem Brett der Text samt Knöpfen Platz haben. Bei sehr großer Schrift ginge das nur ohne Brett, dann rollt er.
            let room = proxy.size.height - 2 * Self.gap - textHeight - (isAtBoard ? instructionHeight : 0)
            // Beim Öffnen misst der erste Durchlauf die Höhe 0, das Brett bekäme sonst eine negative Größe.
            let side = max(0, min(proxy.size.width * 0.76, max(room, proxy.size.height * 0.34), 420) - 2 * BoardFrame.rim)
            let around = 2 * (BoardFrame.rim + Self.gap)
            let stage = showsBoard ? side + around : 0
            // Bei sehr großer Schrift zählt jede Zeile, dann darf das Brett ganz weichen.
            let strip = !showsBoard || typeSize.isAccessibilitySize ? 0 : side * rows / 8 + Self.haze
            let travel = stage - strip
            // Rückt die Karte mit der Seite nach unten, führt das Rollen Kante und Text gemeinsam. Eine eigene Fahrt der Kante liefe dem Text nach.
            let settled = min(strip, settledStrip)
            let height = max(settled, stage - offset)
            let isInHand = isPlayable && offset < 1
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Ein Tipp auf das verdeckte Brett holt es wieder hervor.
                        Color.clear.frame(height: stage).contentShape(Rectangle()).onTapGesture { if offset > travel / 2 { scroll(to: 0, settling: strip) } }
                        VStack(alignment: .leading, spacing: 16) { content }
                            .padding(.horizontal, 16)
                            .padding(.top, Self.lip + Self.fade)
                            .padding(.bottom, 16)
                            .coordinateSpace(.drawerText)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height - settled, alignment: .topLeading)
                            .background(Color.ground)
                            .overlay(alignment: .top) { if showsBoard { grip(isRaised: offset > travel / 2) { scroll(to: $0 ? travel : 0, settling: strip) } } }
                    }
                    .background { ScrollProbe(extent: extent) { startPending(settling: strip) } }
                }
                .scrollPosition($position)
                .scrollTargetBehavior(DrawerSnap(travel: travel))
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { offset = $1 }
                .onScrollPhaseChange { last, phase in
                    isMoving = phase != .idle
                    // Wer selbst wischt, bestimmt die Lage.
                    if phase == .interacting { pending = nil }
                    guard phase == .idle else { return }
                    if last != .animating, offset > 1, offset < travel - 1 {
                        // Fängt auf, was ohne Schwung zwischen beiden Lagen stehen bleibt. Eigene Fahrten bleiben ungestört.
                        scroll(to: offset > travel / 2 ? travel : 0, settling: strip)
                    } else if pending == nil {
                        settledStrip = strip
                    }
                }
                ZStack(alignment: .top) {
                    // Ohne Brett rollt der Text selbst unter die Kopfleiste.
                    if showsBoard {
                        stand(side: side, height: height, room: max(height, strip), isInHand: isInHand)
                        lip.offset(y: height).allowsHitTesting(false)
                    }
                }
                // Verdeckt die Karte einen Teil, rückt das Brett mit der Seite zum nächsten Zug.
                .animation(reduceMotion ? nil : .page, value: focus)
                // Sonst bewegt Wischen auf dem Brett die Karte.
                .allowsHitTesting(isInHand)
            }
            .animation(reduceMotion ? nil : .page, value: isAtBoard)
            .onChange(of: Cue(page: page, answer: answer, travel: travel, strip: strip), initial: true) { old, new in
                // Liegt die Karte auf der neuen Seite tiefer, wird der Inhalt erst kürzer, wenn sie dort ist. Sonst spränge der Text voraus.
                settledStrip = min(settledStrip, new.strip)
                let isRaised = old.travel > 0 && offset > old.travel / 2
                if new.page != old.page {
                    // Erst wenn die neue Seite steht: Vorher fehlt dem Inhalt vielleicht noch Höhe, und die Fahrt begänne mit einem Satz.
                    pending = isRaised && !isPlayable ? new.travel : nil
                    if pending == nil { scroll(to: 0, settling: new.strip) } else { startPending(settling: new.strip) }
                } else if let answer = new.answer, abs(answer.height - (old.answer?.height ?? 0)) > 1 {
                    // Beim Rollen schwankt die Höhe um Bruchteile. Ohne Spielraum begänne die Fahrt dabei immer wieder von vorn.
                    // Nur so weit wie nötig, aber nie über den Anfang der Antwort hinaus.
                    let end = answer.maxY + 12 - (proxy.size.height - strip)
                    pending = new.travel + max(0, min(answer.minY - Self.lip - Self.fade, end))
                    startPending(settling: new.strip)
                } else if new.travel != old.travel, isRaised {
                    // Die Karte liegt höher oder tiefer, der Text bleibt an ihrer Kante stehen.
                    scroll(to: max(0, offset + new.travel - old.travel), settling: new.strip)
                } else if pending == nil, !isMoving {
                    settledStrip = new.strip
                }
            }
        }
        // Unter der Leiste am unteren Rand geht die Karte weiter.
        .background(Color.ground.ignoresSafeArea())
    }

    private func startPending(settling strip: CGFloat) {
        guard let target = pending, extent.limit >= target - 1 else { return }
        afterLayout {
            // Inzwischen kann der Nutzer selbst gewischt oder ein neues Ziel die Fahrt übernommen haben.
            guard pending == target else { return }
            pending = nil
            scroll(to: target, settling: strip)
        }
    }

    /// `strip`: gilt für `settledStrip`, sobald die Karte steht.
    private func scroll(to y: CGFloat, settling strip: CGFloat) {
        // Ohne Fahrt meldet sich auch kein Ende.
        if reduceMotion || abs(offset - y) <= 1 { settledStrip = strip }
        withAnimation(reduceMotion ? nil : .page) { position.scrollTo(y: y) }
    }

    /// Brett auf seinem Grund, bis unter die runden Ecken der Karte.
    /// `room`: Höhe, die das Brett am Ende der Fahrt hat. Danach richtet sich der Ausschnitt, sonst schrumpfte das Brett unterwegs.
    private func stand(side: CGFloat, height: CGFloat, room: CGFloat, isInHand: Bool) -> some View {
        let window = BoardWindow(side: side, inset: BoardFrame.rim + Self.gap, height: room - Self.haze, around: focus, bottom: bottom)
        let shift = max(0, window.shift - Self.haze)
        // Nur über gerolltem Inhalt macht iOS den Rand unter der Kopfleiste unscharf. Deshalb steht der Bereich fest um den Vorlauf gerollt.
        return ScrollView {
            board
                .frame(width: side, height: side)
                .boardFrame()
                .padding(.top, Self.gap)
                .scaleEffect(window.scale, anchor: .top)
                .offset(y: -shift)
                // Bei sehr großer Schrift weicht das Brett ganz, dann soll hinter den Ecken nichts hervorschauen.
                .opacity(min(1, height / 24))
                .accessibilityHidden(height < side / 8)
                .frame(maxWidth: .infinity)
                .padding(.top, Self.lead)
                // Länger als jeder Bildschirm, sonst rollte er zurück, wenn man die Karte nach unten zieht.
                .frame(height: 3000, alignment: .top)
        }
        .scrollPosition($standPosition)
        .scrollDisabled(true)
        .scrollIndicators(.hidden)
        .modifier(BarBlur(shift: shift, gap: Self.gap))
        .overlay(alignment: .top) { tint.allowsHitTesting(false) }
        // Unten endet es unter der Karte, sonst läge es auf dem Text. Nach oben läuft es unter die Kopfleiste.
        // Lässt sich darauf ziehen, bleibt die Kante frei für die Karte. Unter ihr liegt dann nur die Bühne.
        .frame(height: height + (isInHand ? 0 : Self.corner))
        // Auch dort verdeckt die Bühne den Text: Er rollt hinter dem Brett weiter und tauchte sonst über ihm wieder auf.
        .background(alignment: .bottom) { Color.stage.frame(height: height + Self.corner + Self.lead).offset(y: isInHand ? Self.corner : 0).allowsHitTesting(false) }
    }

    /// Im Dunkeln schimmern helle Felder auch unscharf noch so stark durch, dass weiße Schrift darauf zu schwach wäre.
    private var tint: some View {
        LinearGradient(stops: [.init(color: .stage.opacity(0.4), location: 0.8), .init(color: .stage.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: 200)
            // Endet in der Luft über dem ruhenden Brett.
            .offset(y: Self.gap - 200)
            .opacity(colorScheme == .dark ? 1 : 0)
    }

    /// Mehr, als das Brett je nach oben rückt.
    private static var lead: CGFloat { 500 }

    /// Obere Kante der Karte. Sie liegt über dem Text, der darunter verschwindet.
    private var lip: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Self.corner, topTrailingRadius: Self.corner, style: .continuous)
        return shape
            .fill(Color.ground)
            .frame(height: Self.lip)
            .overlay {
                Capsule().fill(Color.outline).frame(width: 36, height: 5).opacity(0.7)
            }
            // Der Text soll unter der Kante auslaufen, nicht abgeschnitten wirken.
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Self.fade).offset(y: Self.fade)
            }
    }

    private func grip(isRaised: Bool, raise: @escaping (Bool) -> Void) -> some View {
        Button { raise(!isRaised) } label: { Color.clear.frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(isRaised ? "Ganzes Brett zeigen" : "Mehr Platz zum Lesen")
            .accessibilityIdentifier("karte")
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// Text auf der Karte, von ihrer Oberkante an.
    static var drawerText: NamedCoordinateSpace { .named("drawerText") }
}

/// Unschärfe unter der Kopfleiste, sobald das Brett sie erreicht. Vorher bleibt es ganz scharf.
/// Animierbar, damit die Lage zählt, die gerade zu sehen ist. Nach dem Ziel der Fahrt stünde das Brett unterwegs scharf hinter dem Titel.
@Animatable
private struct BarBlur: ViewModifier {
    var shift: CGFloat
    @AnimatableIgnored var gap: CGFloat

    func body(content: Content) -> some View {
        content.scrollEdgeEffectHidden(shift <= gap, for: .top)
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

/// Wie weit sich ein Scrollbereich gerade rollen lässt, gefragt bei UIKit.
@MainActor final class ScrollExtent {
    weak var view: UIScrollView?
    var limit: CGFloat {
        guard let view else { return 0 }
        return view.contentSize.height + view.adjustedContentInset.top + view.adjustedContentInset.bottom - view.bounds.height
    }
}

/// Liegt im Inhalt eines Scrollbereichs und meldet, wenn dessen Höhe dort angekommen ist.
/// `onScrollGeometryChange` nennt sie schon ein paar Bilder früher. Eine Fahrt endete dann am alten Ende, also womöglich, bevor sie beginnt.
struct ScrollProbe: UIViewRepresentable {
    var extent: ScrollExtent
    var onResize: () -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.extent = extent
        view.onResize = onResize
    }

    final class Probe: UIView {
        var extent: ScrollExtent?
        var onResize: () -> Void = {}
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard window != nil else { return }
            let ancestors = sequence(first: self as UIView) { $0.superview }
            guard let scroll = ancestors.lazy.compactMap({ $0 as? UIScrollView }).first else { return }
            extent?.view = scroll
            observation = scroll.observe(\.contentSize) { [weak self] _, _ in
                // UIKit ändert die Höhe nur auf dem Hauptthread.
                MainActor.assumeIsolated { self?.onResize() }
            }
        }
    }
}
