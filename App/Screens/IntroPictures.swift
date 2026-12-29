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
            let scale = min((proxy.size.width - 32) / Self.canvas.width, proxy.size.height / Self.canvas.height)
            // Auf großen iPhones ist oben Luft, dann rückt das Bild in die Mitte. Die Treppe steht immer auf dem Boden.
            let alignment: Alignment = page == .opponents ? .bottom : .center
            picture
                .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: alignment)
                .scaleEffect(scale, anchor: page == .opponents ? .bottom : .center)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
        }
        .padding(.top, topInset)
        .padding(.bottom, page == .opponents ? 0 : 16)
    }

    @ViewBuilder private var picture: some View {
        switch page {
        case .board: BoardPicture(isActive: isActive)
        case .opponents: OpponentsPicture()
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

    var isActive: Bool

    @State private var phase = Phase.before
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Jeder Stand blendet über dem vorigen ein, das Brett selbst bleibt dabei stehen.
            TableBoard(placement: phase == .before ? .start : Self.afterMove, lit: phase == .answered ? Self.answer : [])
                .id(phase)
                .zIndex(Double(phase.rawValue))
                .transition(.page)
        }
        .animation(.page, value: phase)
        // Seine Ecken laufen spitz zu, es darf deshalb höher sein als die Fläche.
        .frame(width: 320)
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

/// Je stärker der Gegner, desto höher die Stufe.
private struct OpponentsPicture: View {
    private static let steps: [(level: StrengthLevel, piece: PieceKind, height: CGFloat)] = [(.beginner, .pawn, 44), (.hobby, .knight, 88), (.grandmaster, .king, 132)]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Self.steps, id: \.level) { step in
                VStack(spacing: 0) {
                    Image(Piece(.white, step.piece).imageName).resizable().scaledToFit().frame(width: 84, height: 84)
                        // Im Bild ist unter der Figur etwas Luft, sie soll auf der Stufe stehen.
                        .padding(.bottom, -8)
                    Text(step.level.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        // Die Felder des Bretts sind immer hell.
                        .environment(\.colorScheme, .light)
                        .padding(.top, 14)
                        .frame(maxWidth: .infinity)
                        .frame(height: step.height, alignment: .top)
                        .background(step.level == .hobby ? Color.darkSquare : .lightSquare, in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous))
                }
            }
        }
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
