import ChessDomain
import PlaySession
import SwiftUI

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
    /// Oberkante eines Abschnitts in `.drawerText`, der stehen bleiben soll, wenn der Text darüber höher oder niedriger wird.
    var steady: CGFloat?
    /// Auf dem Brett darf gezogen werden, solange die Karte unten liegt. Eine neue Seite legt sie deshalb ab.
    var isPlayable = false
    @ViewBuilder var board: Board
    @ViewBuilder var content: Content

    @State private var offset: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var standPosition = ScrollPosition(y: Self.lead)
    /// Ziel der Fahrt zu einer neuen Antwort. Sie beginnt erst, wenn der Inhalt so weit gewachsen ist, sonst endet sie zu früh.
    @State private var pending: CGFloat?
    /// Weiter lässt sich gerade nicht rollen.
    @State private var limit: CGFloat = 0
    /// Freie Höhe über der Karte, nach der sich die Länge des Inhalts richtet. Folgt mit Verzögerung.
    @State private var settledStrip: CGFloat = 0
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
    }

    var body: some View {
        GeometryReader { proxy in
            // Auf kleinen iPhones muss unter dem Brett die erste Nachricht samt Antwortknopf Platz haben.
            let share = typeSize.isAccessibilitySize ? 0.34 : 0.48
            // Beim Öffnen misst der erste Durchlauf die Höhe 0, das Brett bekäme sonst eine negative Größe.
            let side = max(0, min(proxy.size.width * 0.76, proxy.size.height * share, 420) - 2 * BoardFrame.rim)
            let around = 2 * (BoardFrame.rim + Self.gap)
            let stage = showsBoard ? side + around : 0
            // Bei sehr großer Schrift zählt jede Zeile, dann darf das Brett ganz weichen.
            let strip = !showsBoard || typeSize.isAccessibilitySize ? 0 : side * rows / 8 + Self.haze
            let travel = stage - strip
            // Rückt die Karte mit der Seite nach unten, führt das Rollen Kante und Text gemeinsam. Eine eigene Fahrt der Kante liefe dem Text nach.
            let settled = min(strip, settledStrip)
            // Bleibt der Text beim Stöbern stehen, rollt nichts. Dann fährt die Kante allein.
            let height = max(steady == nil ? settled : strip, stage - offset)
            let isInHand = isPlayable && offset < 1
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Ein Tipp auf das verdeckte Brett holt es wieder hervor.
                        Color.clear.frame(height: stage).contentShape(Rectangle()).onTapGesture { if offset > travel / 2 { scroll(to: 0) } }
                        VStack(alignment: .leading, spacing: 16) { content }
                            .padding(.horizontal, 16)
                            .padding(.top, Self.lip + Self.fade)
                            .padding(.bottom, 16)
                            .coordinateSpace(.drawerText)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height - settled, alignment: .topLeading)
                            .background(Color.ground)
                            .overlay(alignment: .top) { if showsBoard { grip(isRaised: offset > travel / 2, travel: travel) } }
                    }
                }
                .scrollPosition($position)
                .scrollTargetBehavior(DrawerSnap(travel: travel))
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
            .onChange(of: Cue(page: page, answer: answer, travel: travel)) { old, new in
                let isRaised = old.travel > 0 && offset > old.travel / 2
                if new.page != old.page {
                    // Erst wenn die neue Seite steht: Vorher fehlt dem Inhalt vielleicht noch Höhe, und die Fahrt begänne mit einem Satz.
                    pending = isRaised && !isPlayable ? new.travel : nil
                    if pending == nil { scroll(to: 0) } else { startPending() }
                } else if let answer = new.answer, answer.height != old.answer?.height {
                    // Nur so weit wie nötig, aber nie über den Anfang der Antwort hinaus.
                    let end = answer.maxY + 12 - (proxy.size.height - strip)
                    pending = new.travel + max(0, min(answer.minY - Self.lip - Self.fade, end))
                    startPending()
                } else if new.travel != old.travel, isRaised, steady == nil || offset < new.travel {
                    // Die Karte liegt höher oder tiefer, der Text bleibt an ihrer Kante stehen.
                    scroll(to: max(0, offset + new.travel - old.travel))
                }
            }
            .task(id: strip) {
                // Liegt die Karte auf der neuen Seite tiefer, wird der Inhalt erst kürzer, wenn sie dort ist. Sonst spränge der Text voraus.
                if strip > settledStrip { try? await Task.sleep(for: .milliseconds(500)) }
                if !Task.isCancelled { settledStrip = strip }
            }
            .onChange(of: steady) { old, new in
                // Ohne Fahrt, sonst sähe man den Sprung, den sie ausgleicht.
                guard let old, let new, offset >= travel - 1 else { return }
                position.scrollTo(y: max(travel, offset + new - old))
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
        .background(alignment: .top) { Color.stage.frame(height: height + Self.corner).allowsHitTesting(false) }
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
