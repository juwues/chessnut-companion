import SwiftUI

enum CoachMood: String, CaseIterable {
    case calm, thinking, pleased, concerned

    var face: CoachFace {
        switch self {
        case .calm: .calm
        case .thinking: .thinking
        case .pleased: .pleased
        case .concerned: .concerned
        }
    }
}

/// Der Coach: ein Springer mit Gesicht auf rundem Grund. Reine Zierde, die Aussage steht immer im Text daneben.
///
/// Der Kopf hält still, nur die Miene bewegt sich, und nur wenn sie etwas sagt: Sie wechselt mit einem Blinzeln in die neue
/// Stimmung. Während er überlegt, wandert sein Blick.
struct CoachFigure: View {
    /// Durchmesser des Kreises. Das Ohr ragt darüber hinaus.
    var size: CGFloat = 44
    var mood: CoachMood = .calm
    /// Mit dieser Miene erscheint er. Beim Seitenwechsel ist es die der alten Seite, damit beim Überblenden alles an ihm gleich bleibt.
    var former: CoachMood = .calm

    @State private var face: CoachFace?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CoachDrawing(face: reduceMotion ? mood.face : face ?? former.face)
            // Sonst zöge eine Animation des Bildschirms ringsum die Miene mit.
            .transaction { if reduceMotion { $0.animation = nil } }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            // Verschwindet er oder wechselt die Stimmung erneut, endet die Aufgabe, und die nächste beginnt bei der jetzigen Miene.
            .task(id: Trigger(mood: mood, isStill: reduceMotion)) { try? await express() }
    }

    private struct Trigger: Equatable {
        var mood: CoachMood
        var isStill: Bool
    }

    private func express() async throws {
        let target = mood.face
        guard !reduceMotion else {
            face = target
            return
        }
        let current = face ?? former.face
        if current != target {
            if face == nil {
                face = current
                // Erst steht die neue Seite, dann regt sich das Gesicht. Sonst ginge die Regung im Überblenden unter.
                try await pause(0.4)
            }
            var change = target - current
            change.scale(by: 0.35)
            withAnimation(.easeIn(duration: 0.1)) { face = (current + change).blinking }
            try await pause(0.11)
            withAnimation(.spring(duration: 0.45, bounce: 0.3)) { face = target }
        }
        // Einzelne Blicke mit Pausen statt einer Dauerbewegung: Man sieht, dass er noch dran ist, ohne dass es ablenkt.
        while mood == .thinking {
            for pupil in [CGPoint(x: 58.5, y: 34), target.pupil] {
                try await pause(1.4)
                withAnimation(.smooth(duration: 0.3)) { face = target.looking(to: pupil) }
            }
        }
    }

    /// Wechselt die Stimmung genau am Ende der Pause, bricht `sleep` nicht mehr ab. Ohne die Prüfung schlösse die alte
    /// Aufgabe noch das Auge, und niemand öffnete es wieder.
    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
        try Task.checkCancellation()
    }
}

enum CoachBubbleStyle {
    /// Figur links neben der Blase.
    case compact
    /// Größere Figur über der Blase, wenn der Coach im Mittelpunkt steht.
    case large
}

/// Coach mit Sprechblase. Die Blase wächst mit ihrem Inhalt.
struct CoachBubble<Content: View>: View {
    var style: CoachBubbleStyle = .compact
    var mood: CoachMood = .calm
    /// Siehe `CoachFigure.former`.
    var former: CoachMood = .calm
    /// Bei `.large` neben der Figur, sonst als erste Zeile in der Blase.
    var title: String?
    /// Durchmesser der Figur bei `.large`.
    var figure: CGFloat = 72
    /// In der Zeile einer Liste aus, sie schnitte den Schatten mit gerader Kante ab.
    var castsShadow = true
    /// Solange nur `TypingIndicator` darin steht, bleibt die Blase klein.
    var isTyping = false
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            switch style {
            case .compact:
                HStack(alignment: .top, spacing: 12) {
                    CoachFigure(mood: mood, former: former)
                    bubble(.leading(22)) {
                        if let title { heading(title).font(.headline) }
                        content
                    }
                }
            case .large:
                VStack(alignment: .leading, spacing: 14) {
                    // Unten bündig, damit er bei mehrzeiliger Überschrift auf seiner Sprechblase sitzen bleibt.
                    HStack(alignment: .bottom, spacing: 14) {
                        CoachFigure(size: figure, mood: mood, former: former)
                        if let title { heading(title).font(.title3.weight(.semibold)).frame(minHeight: figure) }
                    }
                    bubble(.top(figure / 2 - 2)) { content }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Coach")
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
            .frame(minHeight: 44)
            // Ist die Karte länger als der Bildschirm, schrumpfte der Rahmen sonst auf die Mindesthöhe, und der Text liefe aus der Blase.
            .fixedSize(horizontal: false, vertical: true)
            .background { SpeechBubble(tail: tail).softSurface(castsShadow: castsShadow) }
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
