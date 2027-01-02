import PlaySession
import SwiftUI

enum CoachMood: String, CaseIterable, Sendable {
    case calm, thinking, pleased, concerned, surprised

    var film: CoachFilm {
        switch self {
        case .calm: .calm
        case .thinking: .thinking
        case .pleased: .pleased
        case .concerned: .concerned
        case .surprised: .surprised
        }
    }
}

/// Jess, der Coach: ein Springer mit Gesicht, in 3D. Reine Zierde, die Aussage steht immer im Text daneben.
///
/// Jess regt sich nur, wenn es etwas sagt: Die Stimmung wechselt mit einem Blinzeln, der Kopf findet dabei in seine neue Haltung. Beim
/// Überlegen wandert der Blick. Nur auf der eigenen Seite in den Einstellungen ist Jess von sich aus lebendig (`isLively`).
struct CoachFigure: View {
    /// Durchmesser des Kreises. Die Ohren ragen darüber hinaus.
    var size: CGFloat = 44
    var mood: CoachMood = .calm
    /// Mit dieser Miene erscheint Jess. Beim Seitenwechsel ist es die der alten Seite, damit beim Überblenden alles gleich bleibt.
    var former: CoachMood = .calm
    /// Regt sich ab und zu von selbst und überrascht beim Antippen. Nur, wo man Jess in Ruhe ansieht und nichts zu lesen oder zu spielen ist.
    var isLively = false

    @State private var shot: CoachShot?
    /// Wohin Jess beim Überlegen zuletzt sah. Die nächste Seite beginnt dort, sonst lägen beim Überblenden zwei Blicke übereinander.
    private static var lastThought = CoachShot.rest(.thinking)
    @State private var thought = Self.lastThought
    @State private var habits = ShuffleBag(CoachScene.habits)
    @State private var surprises = ShuffleBag(CoachScene.surprises)
    /// Eine Überraschung läuft immer zu Ende, Tipps dazwischen zählen nicht.
    @State private var gate = TapGate()
    /// Mit „Bewegung reduzieren“ statt einer Überraschung kurz ihr schönstes Bild.
    @State private var still: CoachShot?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CoachPortrait(shot: reduceMotion ? still ?? .rest(mood) : shot ?? arrival, size: size)
            // Der Film hat seinen eigenen Takt. Eine Animation des Bildschirms ringsum blendete sonst zwei Bilder ineinander.
            .animation(nil, value: shot)
            // Sonst bliebe ein Tipp auf Jess in einem Knopf hier hängen.
            .gesture(TapGesture().onEnded { gate.tap() }, isEnabled: isLively)
            .sensoryFeedback(.impact(weight: .light), trigger: gate.taps)
            .accessibilityHidden(true)
            // Verschwindet die Figur oder wechselt die Stimmung erneut, endet die Aufgabe, und die nächste beginnt beim jetzigen Bild.
            .task(id: Trigger(mood: mood, isStill: reduceMotion, taps: gate.taps)) { try? await express() }
    }

    private var arrival: CoachShot { former == .thinking ? thought : .rest(former) }

    private struct Trigger: Equatable {
        var mood: CoachMood
        var isStill: Bool
        var taps: Int
    }

    private func express() async throws {
        let asked = isLively ? gate.begin() : nil
        defer { if let asked { gate.finish(asked) } }
        guard !reduceMotion else {
            shot = .rest(mood)
            if asked != nil, let surprise = surprises.next() { try await show(surprise) }
            return
        }
        let current = shot ?? arrival
        if mood == .thinking { Self.lastThought = current }
        let path = current.path(to: mood)
        if path.isEmpty {
            // Ab jetzt steht die Seite, die nächste Regung kommt ohne Warten.
            shot = current
        } else {
            // Erst steht die neue Seite, dann regt sich das Gesicht. Sonst ginge die Regung im Überblenden unter.
            if shot == nil { try await pause(0.4) }
            try await play(path)
        }
        // Einzelne Blicke mit Pausen statt einer Dauerbewegung: Man sieht, dass Jess noch dran ist, ohne dass es ablenkt.
        let glance = CoachFilm.glance.frames.indices.map { CoachShot(film: .glance, index: $0) }
        while mood == .thinking {
            try await pause(1.4)
            try await play(glance)
            try await pause(1.4)
            try await play(glance.dropLast().reversed())
        }
        guard isLively, mood == .calm else { return }
        if let asked {
            if let surprise = surprises.next() { try await perform(surprise) }
            // Schon jetzt, nicht erst am Ende der Aufgabe: Danach laufen darin die Regungen weiter, und die darf ein Tipp unterbrechen.
            gate.finish(asked)
        }
        while let habit = habits.next() {
            // Lang genug, dass man in Ruhe lesen kann, und nie im selben Takt.
            try await pause(.random(in: 3...6.5))
            try await perform(habit)
        }
    }

    private func perform(_ scene: CoachScene) async throws {
        await scene.film.prepare()
        try Task.checkCancellation()
        for beat in scene.beats {
            let indices = Array(stride(from: beat.from, through: beat.to, by: beat.from <= beat.to ? 1 : -1))
            try await play(indices.map { CoachShot(film: scene.film, index: $0) })
            if beat.pause > 0 { try await pause(beat.pause) }
        }
        shot = .rest(.calm)
    }

    private func show(_ scene: CoachScene) async throws {
        defer { still = nil }
        await scene.film.prepare()
        still = CoachShot(film: scene.film, index: scene.still)
        try await pause(2)
    }

    /// Hält den Takt auch auf einem langsamen Gerät: Kommt ein Bild zu spät, fällt es weg, das letzte nie.
    private func play(_ shots: [CoachShot]) async throws {
        let start = ContinuousClock.now
        for (index, next) in shots.enumerated() {
            let end = start + .seconds(Double(index + 1) / CoachFilm.rate)
            if index < shots.count - 1, ContinuousClock.now > end { continue }
            shot = next
            if mood == .thinking { Self.lastThought = next }
            try await Task.sleep(until: end, tolerance: .milliseconds(4))
            try Task.checkCancellation()
        }
    }

    /// Endet die Aufgabe genau am Ende der Pause, bricht `sleep` nicht mehr ab. Ohne die Prüfung spielte sie noch ein Bild.
    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
        try Task.checkCancellation()
    }
}

enum CoachBubbleStyle {
    /// Figur links neben der Blase.
    case compact
    /// Ebenso, wo der Coach eine Partie zusammenfasst. Der Text ist dort länger, deshalb steht die Figur bei sehr großer Schrift über der Blase.
    case summary
    /// Große Figur über der Blase, daneben die Überschrift. Nur auf der eigenen Seite von Jess.
    case portrait
}

/// Coach mit Sprechblase. Die Blase wächst mit ihrem Inhalt.
struct CoachBubble<Content: View>: View {
    var style: CoachBubbleStyle = .compact
    var mood: CoachMood = .calm
    /// Siehe `CoachFigure.former`.
    var former: CoachMood = .calm
    /// Erste Zeile in der Blase, bei `.portrait` neben der Figur.
    var title: String?
    /// In der Zeile einer Liste aus, sie schnitte den Schatten mit gerader Kante ab.
    var castsShadow = true
    /// Siehe `CoachFigure.isLively`.
    var isLively = false
    /// Solange nur `TypingIndicator` darin steht, bleibt die Blase klein.
    var isTyping = false
    /// Räumt die Blase weg, immer an derselben Stelle, egal was gerade darin steht. Nicht bei `.portrait`.
    var dismiss: DismissButton?
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Durchmesser der Figur.
    private var figure: CGFloat {
        switch style {
        case .compact, .summary: 44
        case .portrait: 104
        }
    }

    var body: some View {
        Group {
            switch style {
            case .compact, .summary:
                let isStacked = style == .summary && typeSize.isAccessibilitySize
                let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    CoachFigure(size: figure, mood: mood, former: former)
                    bubble(isStacked ? .top(figure / 2 - 2) : .leading(figure / 2)) {
                        if let dismiss {
                            closable(dismiss)
                        } else {
                            if let title { heading(title).font(.headline) }
                            content
                        }
                    }
                }
            case .portrait:
                VStack(alignment: .leading, spacing: 14) {
                    // Unten bündig, damit er bei mehrzeiliger Überschrift auf seiner Sprechblase sitzen bleibt.
                    HStack(alignment: .bottom, spacing: 14) {
                        CoachFigure(size: figure, mood: mood, former: former, isLively: isLively)
                        if let title { heading(title).font(.title3.weight(.semibold)).frame(minHeight: figure) }
                    }
                    bubble(.top(figure / 2 - 2)) { content }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Coach")
    }

    /// Das Kreuz steht in der ersten Zeile. Bei sehr großer Schrift steht es unter dem Text, sonst bliebe daneben je Zeile ein Wort, und
    /// die höhere Blase schöbe das Brett unter die Kopfleiste.
    @ViewBuilder private func closable(_ dismiss: DismissButton) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        // Die Fläche zum Tippen ragt in den Rand der Blase, damit das Kreuz auf Höhe der Zeile steht. Vorgelesen wird es nach dem Text.
        let cross = dismiss.padding(.vertical, isLarge ? 0 : -11).accessibilitySortPriority(-1)
        if let title, !isLarge {
            HStack(alignment: .top, spacing: 4) {
                heading(title).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                cross
            }
            // Was darunter zum Tippen höher ragt, als es aussieht, nimmt dem Kreuz nichts weg.
            .zIndex(1)
            content
        } else {
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
            layout {
                VStack(alignment: .leading, spacing: 8) {
                    if let title { heading(title).font(.headline) }
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                cross
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func bubble(_ tail: SpeechBubble.Tail, @ViewBuilder _ inner: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: inner)
            .frame(maxWidth: isTyping ? nil : .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            // Mindestens so hoch wie die Figur, sonst säße der Zipfel bei einer Zeile in der Rundung.
            .frame(minHeight: style == .portrait ? 44 : figure)
            // Ist die Karte länger als der Bildschirm, schrumpfte der Rahmen sonst auf die Mindesthöhe, und der Text liefe aus der Blase.
            .fixedSize(horizontal: false, vertical: true)
            .background { SpeechBubble(tail: tail).softSurface(shadow: castsShadow ? 0.07 : 0) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Abgerundetes Rechteck mit Zipfel. Der Zipfel ragt über den Rahmen hinaus.
struct SpeechBubble: Shape {
    enum Tail: Hashable, Sendable {
        /// Links, in diesem Abstand von oben.
        case leading(CGFloat)
        /// Oben, in diesem Abstand von links.
        case top(CGFloat)
    }

    var tail: Tail

    func path(in rect: CGRect) -> Path {
        let body = Path(roundedRect: rect, cornerRadius: 22, style: .continuous)
        var tip = Path()
        switch tail {
        case .leading(let y):
            tip.addLines([
                CGPoint(x: rect.minX + 2, y: rect.minY + y - 8), CGPoint(x: rect.minX - 9, y: rect.minY + y),
                CGPoint(x: rect.minX + 2, y: rect.minY + y + 8),
            ])
        case .top(let x):
            tip.addLines([
                CGPoint(x: rect.minX + x - 10, y: rect.minY + 2), CGPoint(x: rect.minX + x + 2, y: rect.minY - 12),
                CGPoint(x: rect.minX + x + 12, y: rect.minY + 2),
            ])
        }
        tip.closeSubpath()
        return body.union(tip)
    }
}
