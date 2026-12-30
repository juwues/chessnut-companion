import SwiftUI

/// Bild zu einer Seite der Einführung. Brett, Telefone und Figuren sind gerendert (`scripts/intro-pictures/`), was sich regt, liegt als eigene Ebene darüber.
/// Die Aussage steht immer im Text darunter.
struct IntroPicture: View {
    /// So breit sind alle Bilder gerendert. Zu sehen sein muss nur die Mitte, der Rand ist Auslauf für die Schatten.
    private static let width: CGFloat = 440
    private static let visibleWidth: CGFloat = 351
    private static func canvasHeight(_ page: IntroPage) -> CGFloat { page == .title ? 345 : 234 }

    /// So hoch ist das Bild, wenn es die Breite ausfüllt.
    static func height(of page: IntroPage, width: CGFloat) -> CGFloat { canvasHeight(page) * width / visibleWidth }

    var page: IntroPage
    /// Erst auf der sichtbaren Seite regt sich etwas, sonst verpasst man es.
    var isActive: Bool

    /// Das Brett leuchtet, oder Jess hat eine Idee.
    @State private var isOn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let canvas = CGSize(width: Self.width, height: Self.canvasHeight(page))
            // Beim ersten Durchgang ist noch kein Platz vergeben.
            let scale = max(0.01, min(proxy.size.width / Self.visibleWidth, proxy.size.height / canvas.height))
            scene
                .frame(width: canvas.width, height: canvas.height)
                // Füllt das Bild bei sehr großer Schrift die Breite nicht aus, liefen die Schatten sonst gegen eine Kante.
                .mask { SideFade(share: Self.width * scale < proxy.size.width ? 0.13 : 0) }
                .scaleEffect(scale, anchor: .bottom)
                // Steht unten auf: Manche Telefone und Stufen laufen über den Rand hinaus.
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .task(id: isActive) {
            guard isActive, !isOn else { return }
            if !reduceMotion {
                do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            }
            isOn = true
        }
    }

    @ViewBuilder private var scene: some View {
        switch page {
        // Etwas nach links, das Telefon stieße sonst fast an den Rand des Fensters.
        case .title: Image(.introTitle).offset(x: -6)
        case .board:
            Image(.introBoard).overlay { Image(.introBoardLit).opacity(isOn ? 1 : 0).animation(light, value: isOn) }
        case .opponents: Image(.introOpponents).offset(y: 7)
        case .coach: coach
        case .together:
            // Worüber sich die Geräte verbinden.
            Image(.introTogether).overlay(alignment: .topLeading) {
                Image(systemName: "wifi")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.connection)
                    .frame(width: 32, height: 32)
                    .background(Color.ground, in: .circle)
                    .shadow(color: .black.opacity(0.3), radius: 5, y: 3)
                    .environment(\.colorScheme, .dark)
                    .offset(x: 134, y: 112)
            }
        case .lichess:
            // Erst spielen, dann besprechen.
            Image(.introLichess).overlay {
                Image(systemName: "arrow.right").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white).offset(y: 13)
            }
        case .setup: EmptyView()
        }
    }

    /// Reines Überblenden, das darf auch mit „Bewegung reduzieren“ bleiben.
    private let light = Animation.easeOut(duration: 0.6)

    /// So meldet sich Jess in der Partie. Antippen kann man die Rückfrage erst dort.
    private var coach: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            CoachFigure(size: 104).offset(x: 70, y: 105)
            ZStack {
                Image(.introBulb)
                Image(.introBulbLit).opacity(isOn ? 1 : 0).animation(light, value: isOn)
            }
            .offset(x: 97, y: 18)
            Text("Schau noch einmal auf deine Dame.")
                .font(.callout)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(width: 184, alignment: .leading)
                .background { SpeechBubble(tail: .leading(44)).softSurface() }
                .offset(x: 190, y: 72)
            Text("Was wäre besser?")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18)
                .frame(height: 40)
                .tinted(in: .capsule)
                .background(Color.ground, in: .capsule)
                .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
                .frame(width: 184, alignment: .trailing)
                .opacity(isOn ? 1 : 0)
                .offset(x: 190, y: isOn || reduceMotion ? 160 : 166)
                // Erst der Einfall, dann was man dazu fragen kann.
                .animation(.easeOut(duration: 0.3).delay(0.5), value: isOn)
        }
    }
}

/// Läuft links und rechts weich aus. `share` ist der Anteil der Breite je Seite.
private struct SideFade: View {
    var share: CGFloat

    var body: some View {
        // Sanft an beiden Enden, eine gerade Rampe sähe man wieder als Kante.
        let rise: [Gradient.Stop] = (0...8).map { step in
            let t = Double(step) / 8
            return Gradient.Stop(color: .black.opacity(share == 0 ? 1 : t * t * (3 - 2 * t)), location: CGFloat(t) * share)
        }
        let fall: [Gradient.Stop] = rise.reversed().map { Gradient.Stop(color: $0.color, location: 1 - $0.location) }
        return LinearGradient(stops: rise + fall, startPoint: .leading, endPoint: .trailing)
    }
}
