import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Bild zu einer Seite der Einführung, aus denselben Bausteinen wie die App. Die Aussage steht immer im Text darunter.
struct IntroPicture: View {
    /// Alle Bilder sind für diese Fläche gezeichnet und werden als Ganzes skaliert.
    private static let canvas = CGSize(width: 340, height: 216)

    var page: IntroPage
    /// Erst auf der sichtbaren Seite wird gezogen, sonst verpasst man den Zug.
    var isActive: Bool
    /// So viel verdeckt oben der Knopf zum Überspringen.
    var topInset: CGFloat

    var body: some View {
        GeometryReader { proxy in
            // Beim ersten Durchgang ist noch kein Platz vergeben.
            let scale = max(0.01, min((proxy.size.width - 32) / Self.canvas.width, proxy.size.height / Self.canvas.height))
            // Auf großen iPhones bleibt oben Luft, dann steht das Bild in der Mitte. Nur die Treppe wächst mit.
            let height = proxy.size.height / scale
            picture(height)
                .frame(width: Self.canvas.width, height: height)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(.top, topInset)
        .padding(.bottom, page == .opponents ? 0 : 16)
    }

    @ViewBuilder private func picture(_ height: CGFloat) -> some View {
        switch page {
        case .board: BoardPicture(height: height, isActive: isActive)
        case .opponents: OpponentsPicture(height: height)
        case .coach: CoachPicture(isActive: isActive)
        case .together: ClockPicture()
        case .setup: EmptyView()
        }
    }
}

/// Du ziehst, und auf dem Brett leuchtet die Antwort. Danach steht das Bild still.
private struct BoardPicture: View {
    private enum Phase: Int { case before, played, answered }

    private static let afterMove = Placement(fen: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR") ?? .start
    private static let answer = Set(["e7", "e5"].compactMap { Square($0) })

    var height: CGFloat
    var isActive: Bool

    @State private var phase = Phase.before
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let width = min(340, height * 1.5)
        ZStack {
            // Jeder Stand blendet über dem vorigen ein, das Brett selbst bleibt dabei stehen.
            TableBoard(placement: phase == .before ? .start : Self.afterMove, lit: phase == .answered ? Self.answer : [])
                .id(phase)
                .zIndex(Double(phase.rawValue))
                .transition(.page)
        }
        .animation(.page, value: phase)
        // Seine Ecken laufen spitz zu, es darf deshalb höher sein als die Fläche.
        .frame(width: width, height: width * 0.8)
        .task(id: isActive) { if isActive { await play() } }
    }

    private func play() async {
        guard !reduceMotion else {
            phase = .answered
            return
        }
        while let next = Phase(rawValue: phase.rawValue + 1) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            phase = next
        }
    }
}

/// Je stärker der Gegner, desto höher die Stufe. Steht auf dem unteren Rand.
private struct OpponentsPicture: View {
    /// `share`: Höhe der Stufe, die oberste ist 1.
    private static let steps: [(level: StrengthLevel, piece: PieceKind, share: CGFloat)] = [(.beginner, .pawn, 0.33), (.hobby, .knight, 0.66), (.grandmaster, .king, 1)]
    private static let piece: CGFloat = 84
    /// So viel Luft hat eine Figur in ihrem Bild unter sich.
    private static let gap: CGFloat = 9

    var height: CGFloat

    var body: some View {
        let top = min(height - Self.piece + Self.gap, 190)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Self.steps, id: \.level) { step in
                VStack(spacing: 0) {
                    Image(Piece(.white, step.piece).imageName).resizable().scaledToFit().frame(width: Self.piece, height: Self.piece).padding(.bottom, -Self.gap)
                    Text(step.level.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        // Die Felder des Bretts sind immer hell.
                        .environment(\.colorScheme, .light)
                        .padding(.top, 14)
                        .frame(maxWidth: .infinity)
                        .frame(height: top * step.share, alignment: .top)
                        .background(step.level == .hobby ? Color.darkSquare : .lightSquare, in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous))
                        .zIndex(-1)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

/// So meldet er sich in der Partie, hier nach 1. e4 d5 2. Dg4.
private struct CoachPicture: View {
    private static let figure: CGFloat = 84

    var isActive: Bool

    var body: some View {
        VStack(spacing: 12) {
            CoachBubble(style: .large, mood: isActive ? .concerned : .calm, figure: Self.figure) {
                Text("Deine Dame steht ungeschützt, der Läufer kann sie schlagen.").foregroundStyle(Color.ink)
            }
            .overlay(alignment: .topLeading) {
                Text("Ich passe mit auf")
                    .font(.title3.weight(.semibold))
                    // Steht auf dem Filz, der immer dunkel ist.
                    .foregroundStyle(.white)
                    .padding(.leading, Self.figure + 14)
                    .frame(height: Self.figure)
            }
            UserBubble(text: "Was wäre besser?")
        }
    }
}
