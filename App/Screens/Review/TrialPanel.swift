import ChessDomain
import PlaySession
import SwiftUI

/// Ein ausprobierter Zug: ob er besser gewesen wäre und wie es weitergehen könnte. Welcher Zug es ist, steht im Kopf darüber.
struct TrialPanel: View {
    var trial: MoveExplorer.Trial
    /// Was in der Partie geschah. Steht sonst schon im Kopf.
    var instead: String
    var record: GameRecord
    /// Zu zweit steht dabei, für wen etwas besser ist.
    var viewpoint: String?
    var follow: (Int) -> Void
    /// Spielt die gezeigte Stellung weiter. `nil`, wo sie schon entschieden ist.
    var resume: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if typeSize.isAccessibilitySize {
            // So groß passt neben einen Zug kein zweiter, dann stehen sie untereinander.
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(instead).foregroundStyle(Color.inkMuted).padding(.horizontal, 16)
                        verdict
                        heading
                        moves
                        button
                    }
                    .padding(.vertical, 16)
                }
                .fades(at: .top)
                .onChange(of: trial.current) { _, current in withAnimation(reduceMotion ? nil : .page) { reader.scrollTo(current) } }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                verdict.padding(.top, 4)
                heading.padding(.top, 16)
                MoveTimeline(trial: trial, record: record, follow: follow).padding(.top, 8)
                Spacer(minLength: 8)
                button
            }
            .padding(.bottom, 4)
        }
    }

    // MARK: - Was der Zug gebracht hätte

    /// Erst das Urteil, dann die Zahlen dazu.
    private var verdict: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let comparison = trial.comparison { Text(words(comparison)).font(.title3.weight(.semibold)) }
            chance
        }
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.75)
        // Die Zeile mit dem Urteil behält ihren Platz, solange noch gerechnet wird.
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 16)
    }

    private func words(_ comparison: MoveExplorer.Trial.Comparison) -> String {
        switch comparison {
        case .better: "Besser für \(viewpoint ?? "dich")"
        case .similar: "Etwa gleich gut"
        case .worse: "Schlechter für \(viewpoint ?? "dich")"
        }
    }

    private var chance: some View {
        let now = trial.winChance.map { Int($0.rounded()) }, before = trial.playedWinChance.map { Int($0.rounded()) }
        let title = viewpoint.map { "Die Gewinnchance für \($0)" } ?? "Deine Gewinnchance"
        return Group {
            if let now {
                let value = Text("\(now) %").fontWeight(.semibold).foregroundStyle(Color.ink)
                if let before, before != now { Text("\(title) wäre \(value) statt \(before) %") } else if before == now { Text("\(title) bliebe bei \(value)") } else { Text("\(title) wäre \(value)") }
            } else {
                Text("Gewinnchance wird berechnet …")
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(Color.inkMuted)
    }

    // MARK: - Wie es weitergehen könnte

    private var heading: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("So könnte es weitergehen").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Oder zieh selbst auf dem Brett.").font(.footnote).foregroundStyle(Color.inkMuted)
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Bei sehr großer Schrift zählt die Breite für die Wörter, und die Züge lassen sich auch antippen.
            if !typeSize.isAccessibilitySize {
                StepArrow(symbol: "chevron.left", label: "Vorheriger Zug", isPossible: trial.current > 0) { follow(trial.current - 1) }
                StepArrow(symbol: "chevron.right", label: "Nächster Zug", isPossible: trial.current + 1 < trial.moves.count) { follow(trial.current + 1) }
            }
        }
        .padding(.horizontal, 16)
    }

    private var moves: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(trial.moves.enumerated()), id: \.offset) { index, move in row(index, move) }
            if trial.isLooking { Text("Wird berechnet …").font(.subheadline).foregroundStyle(Color.inkMuted).padding(.horizontal, 8).frame(minHeight: 44) }
        }
        .padding(.horizontal, 8)
    }

    private func row(_ index: Int, _ move: PlayedMove) -> some View {
        let wording = MoveWording(move), isShown = index == trial.current
        let detail = record.mover(of: move, wording)
        return Button { follow(index) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(wording.text).foregroundStyle(Color.ink)
                Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
            .multilineTextAlignment(.leading)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .marked(isShown)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(wording.text), \(detail)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .id(index)
    }

    @ViewBuilder private var button: some View {
        if let resume { Button("Ab hier weiterspielen", action: resume).buttonStyle(.primary).controlSize(.small).padding(.horizontal, 16) }
    }
}

private extension GameRecord {
    /// Wer zieht, und ob der König dabei angegriffen wird.
    func mover(of move: PlayedMove, _ wording: MoveWording) -> String {
        name(of: move.side) + (wording.isCheckmate ? ", Schachmatt" : wording.isCheck ? ", Schach" : "")
    }
}

/// Wie es weitergehen könnte, als Linie mit einem Punkt je Zug. Eine Reihe, in der alles gilt, deshalb ohne Kästen: Die hießen „such dir einen aus“.
///
/// Der Zug auf dem Brett steht immer ganz links. So ist zu sehen, was als Nächstes kommt. Wischen blättert, und die Linie rastet bei jedem Zug ein.
private struct MoveTimeline: View {
    var trial: MoveExplorer.Trial
    var record: GameRecord
    var follow: (Int) -> Void
    /// Von einem Punkt zum nächsten.
    @ScaledMetric(relativeTo: .callout) private var step: CGFloat = 124
    @State private var position = ScrollPosition(edge: .leading)
    /// Der Finger führt, oder der Schwung danach. Fährt die Linie von selbst, darf sie auf dem Weg keine Züge auswählen.
    @State private var isByHand = false
    /// Wohin die Linie zuletzt gerollt ist, egal wodurch.
    @State private var stop = 0
    /// Wo sie stand, als der Finger sie anfasste.
    @State private var start = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let margin: CGFloat = 16

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(trial.moves.enumerated()), id: \.offset) { index, move in item(index, move) }
                // Erst mit diesem Platz dahinter kann auch der letzte Zug ganz links stehen.
                Text(trial.isLooking ? "Wird berechnet …" : "")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
                    .frame(height: 24)
                    .padding(.top, 28)
                    .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in max(0, width - Self.margin - step) }
            }
            .padding(.leading, Self.margin)
        }
        .scrollPosition($position)
        .scrollTargetBehavior(Notches(step: step, start: start, stop: stop))
        .scrollIndicators(.hidden)
        // Was links hinausrollt, verschwindet weich. Nur die Linie läuft durch: Davor war ja schon etwas.
        .overlay(alignment: .leading) {
            LinearGradient(colors: [.ground, .ground.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: Self.margin).padding(.top, 24).allowsHitTesting(false)
        }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { start = stop }
            isByHand = phase == .interacting || phase == .decelerating
        }
        .onScrollGeometryChange(for: Int.self) { [step] in Int(($0.contentOffset.x / step).rounded()) } action: { _, index in
            guard isByHand, index != stop, trial.moves.indices.contains(index) else { return }
            stop = index
            follow(index)
        }
        .onChange(of: trial.current) { _, current in if current != stop { scroll(to: current) } }
        .onAppear { if trial.current != 0 { scroll(to: trial.current) } }
    }

    private func scroll(to index: Int) {
        stop = index
        // Kommt ein Zug dazu, ist die Linie noch nicht lang genug.
        afterLayout { withAnimation(reduceMotion ? nil : .page) { position.scrollTo(x: CGFloat(index) * step) } }
    }

    private func item(_ index: Int, _ move: PlayedMove) -> some View {
        let wording = MoveWording(move), isShown = index == trial.current, who = record.mover(of: move, wording)
        return Button { follow(index) } label: {
            VStack(alignment: .leading, spacing: 4) {
                point(index).padding(.bottom, 4)
                MoveStep(wording: wording, isStrong: isShown)
                Text(who).font(.footnote).foregroundStyle(Color.inkMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.trailing, 8)
            .frame(width: step, alignment: .leading)
            .contentShape(Rectangle())
            // Beim Antippen wechselt der Punkt seine Form. Mit dem Loslassen überblendet, fehlte er kurz auf der Linie.
            .transaction { $0.animation = nil }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(wording.text), \(who)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    /// Gefüllt ist, was schon auf dem Brett steht, am größten der letzte Zug davon.
    private func point(_ index: Int) -> some View {
        let isShown = index == trial.current, isDone = index <= trial.current, size: CGFloat = isShown ? 16 : 12
        return ZStack {
            Circle().fill(Color.ground).frame(width: size + 6, height: size + 6)
            if isDone { Circle().fill(Color.action).frame(width: size, height: size) } else { Circle().strokeBorder(Color.outline, lineWidth: 2).frame(width: size, height: size) }
        }
        .frame(width: 16, height: 20)
        .background(alignment: .leading) {
            if index + 1 < trial.moves.count || trial.isLooking {
                Rectangle().fill(index < trial.current ? Color.action : .outline).frame(width: step, height: 2).offset(x: 8)
            }
        }
    }

    /// Rastet bei jedem Zug ein. Der Finger zieht die Linie beliebig weit, der Schwung danach bringt höchstens einen Zug: Mehr käme das Brett nicht hinterher.
    private struct Notches: ScrollTargetBehavior {
        var step: CGFloat
        var start: Int
        var stop: Int

        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            let wanted = (target.rect.origin.x / step).rounded(), reach = start == stop ? 1 : 0
            target.rect.origin.x = min(max(wanted, CGFloat(min(start, stop) - reach)), CGFloat(max(start, stop) + reach)) * step
        }
    }
}

/// Runder Pfeil, einen Schritt vor oder zurück. Wohin es nicht weitergeht, dorthin zeigt auch keiner. Sein Platz bleibt frei, damit daneben nichts verrutscht.
struct StepArrow: View {
    var symbol: String
    var label: String
    var isPossible: Bool
    /// Die typische Aktion des Bildschirms, also seine Hauptaktion. Nur wo es keine andere gibt.
    var isMain = false
    var action: () -> Void

    var body: some View {
        ZStack {
            if isPossible {
                Button(action: action) {
                    let icon = Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                    if isMain { icon.mainSurface(in: .circle, isEnabled: true) } else { icon.tinted(in: .circle) }
                }
                .buttonStyle(PressStyle())
                // Gedrückt gehalten geht es weiter, wie bei den Pfeiltasten einer Tastatur.
                .buttonRepeatBehavior(.enabled)
                .accessibilityLabel(label)
            }
        }
        .frame(width: 44, height: 44)
    }
}

// MARK: - Aufgehen

extension AnyTransition {
    /// Eine Kachel wächst zur Seite auf, die sie öffnet, und die Seite schrumpft wieder auf sie zurück. Beide Lagen in den Koordinaten des Inhalts.
    /// `bottom`: wie weit der Inhalt unten über seinen Rahmen hinausragt.
    @MainActor static func unfold(_ tile: some View, from start: CGRect, to page: CGRect, bottom: CGFloat) -> AnyTransition {
        .modifier(active: Unfold(progress: 0, tile: tile, start: start, page: page, bottom: bottom),
                  identity: Unfold(progress: 1, tile: tile, start: start, page: page, bottom: bottom))
    }
}

/// Kachel und Seite wachsen gemeinsam in einem Ausschnitt. Erst geht der Inhalt der Kachel, dann kommt der der Seite.
/// Kein Glas: Eigenes stürzt unter iOS 27 ab (#138). `navigationTransition(.zoom)` gibt es nur für ganze Bildschirme, das Brett soll aber stehen bleiben.
private struct Unfold<Tile: View>: ViewModifier, Animatable {
    var progress: CGFloat
    let tile: Tile
    let start: CGRect
    let page: CGRect
    let bottom: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// Die Rundung unten liegt außerhalb des Bildschirms.
    private static var corner: CGFloat { 22 }

    func body(content: Content) -> some View {
        let full = CGRect(x: page.minX - 1, y: page.minY - 1, width: page.width + 2, height: page.height + bottom + Self.corner + 1)
        let now = CGRect(x: between(start.minX, full.minX), y: between(start.minY, full.minY), width: between(start.width, full.width), height: between(start.height, full.height))
        let window = Window(rect: now, radius: between(14, Self.corner))
        content
            .scaleEffect(now.width / full.width, anchor: UnitPoint(x: 0, y: page.minY / max(page.maxY, 1)))
            .offset(x: now.minX - full.minX, y: now.minY - full.minY)
            .opacity(ramp(from: 0.3, to: 0.65))
            .background {
                // Deckt, bis die Seite es selbst tut. Danach nicht mehr: Beim Herunterziehen bliebe sonst eine leere Fläche stehen.
                ZStack {
                    window.fill(Color.surface)
                    window.fill(Color.ground).opacity(ramp(from: 0, to: 0.3))
                    window.stroke(Color.hairline, lineWidth: 1)
                }
                .opacity(1 - ramp(from: 0.75, to: 1))
            }
            .overlay(alignment: .topLeading) {
                if progress < 0.3 {
                    tile
                        .frame(width: start.width, height: start.height)
                        .scaleEffect(now.width / max(start.width, 1), anchor: .topLeading)
                        .offset(x: now.minX, y: now.minY)
                        .opacity(1 - ramp(from: 0.05, to: 0.3))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .mask { window }
    }

    private func between(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * progress }
    private func ramp(from: CGFloat, to: CGFloat) -> CGFloat { min(1, max(0, (progress - from) / (to - from))) }
}

private struct Window: Shape {
    var rect: CGRect
    var radius: CGFloat

    nonisolated func path(in _: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: radius, style: .continuous) }
}
