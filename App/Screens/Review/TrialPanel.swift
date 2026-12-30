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
        ScrollViewReader { reader in
            Group {
                if typeSize.isAccessibilitySize {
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
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        verdict.padding(.top, 4)
                        heading.padding(.top, 12)
                        ScrollView { moves.padding(.vertical, 8) }.scrollBounceBehavior(.basedOnSize).fades(at: .top).fades(at: .bottom)
                        button.padding(.top, 8)
                    }
                    .padding(.bottom, 4)
                }
            }
            .onChange(of: trial.current) { _, current in
                // Der gezeigte Zug steht in der Mitte, so sind auch der davor und der danach zu sehen.
                withAnimation(reduceMotion ? nil : .page) { reader.scrollTo(current, anchor: typeSize.isAccessibilitySize ? nil : .center) }
            }
        }
    }

    // MARK: - Was der Zug gebracht hätte

    /// Erst das Urteil, dann die Zahlen dazu.
    private var verdict: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            if let comparison = trial.comparison {
                Text(words(comparison)).font(.headline)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            chance
        }
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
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
        let title = viewpoint.map { "Gewinnchance für \($0)" } ?? "Deine Gewinnchance"
        return Group {
            if let now {
                let value = Text("\(now) %").fontWeight(.semibold).foregroundStyle(Color.ink)
                if let before, before != now { Text("Gewinnchance \(value) statt \(before) %") } else { Text("Gewinnchance \(value)") }
            } else {
                Text("Gewinnchance wird berechnet …")
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(Color.inkMuted)
        .accessibilityLabel(title)
        .accessibilityValue(now.map { now in before.map { "\(now) statt \($0) Prozent" } ?? "\(now) Prozent" } ?? "wird berechnet")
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
        let who = record.name(of: move.side), detail = wording.isCheckmate ? "\(who), Schachmatt" : wording.isCheck ? "\(who), Schach" : who
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        return Button { follow(index) } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize { PieceTile(piece: wording.piece, size: 28) }
                layout {
                    Text(wording.text).foregroundStyle(Color.ink)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.leading)
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            // Untereinander gehört der Name sichtbar zum Zug darüber, nicht zum nächsten.
            .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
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

/// Runder Pfeil, einen Schritt vor oder zurück. Wohin es nicht weitergeht, dorthin zeigt auch keiner. Sein Platz bleibt frei, damit daneben nichts verrutscht.
struct StepArrow: View {
    var symbol: String
    var label: String
    var isPossible: Bool
    var action: () -> Void

    var body: some View {
        ZStack {
            if isPossible {
                Button(action: action) {
                    Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).tinted(in: .circle)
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
