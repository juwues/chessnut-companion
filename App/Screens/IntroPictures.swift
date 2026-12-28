import ChessDomain
import Coach
import EngineKit
import PlaySession
import SwiftUI

/// Bild zu einer Seite der Einführung, aus denselben Bausteinen wie die App. Die Aussage steht immer im Text darunter.
struct IntroPicture: View {
    /// Alle Bilder sind für diese Fläche gezeichnet und werden als Ganzes skaliert.
    private static let canvas = CGSize(width: 340, height: 290)

    var page: IntroPage
    /// Erst auf der sichtbaren Seite wird gezogen, sonst verpasst man den Zug.
    var isActive: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            let scale = min((proxy.size.width - 32) / Self.canvas.width, proxy.size.height / Self.canvas.height)
            picture
                .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .bottom)
                .scaleEffect(scale, anchor: .bottom)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        // Darüber schwebt der Knopf zum Überspringen.
        .padding(.top, IntroView.closeButtonHeight(typeSize))
        .background(.felt, ignoresSafeAreaEdges: [])
        .dynamicTypeSize(.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        switch page {
        case .board: BoardPicture(isActive: isActive)
        case .opponents: OpponentsPicture()
        case .coach: CoachPicture()
        case .review: ReviewPicture(isActive: isActive)
        case .together: ClockPicture()
        case .connect: ConnectPicture()
        case .setup: EmptyView()
        }
    }
}

/// Das Brett auf dem Tisch, wie im Fenster, das es sucht: Farbe bekommt es erst verbunden, dann mit seiner echten Stellung.
private struct ConnectPicture: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isConnected = model.hub.state.isConnected
        TableBoard(placement: isConnected ? model.hub.livePlacement ?? .start : .start)
            .frame(width: 300)
            .saturation(isConnected ? 1 : 0)
            .animation(.page, value: isConnected)
            .padding(.bottom, 40)
    }
}

/// Spielt einen Zug vor und zeigt dann, was darauf folgt. Danach steht das Bild still.
private struct MovePreview: View {
    var fen: String
    var move: String
    /// Felder, die nach dem Zug leuchten.
    var lit: Set<Square> = []
    var annotation: BoardAnnotation = .none
    var isActive: Bool

    private enum Phase: Int { case before, played, shown }

    @State private var phase = Phase.before
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let move = ChessMove(uci: self.move)
        let after = move.flatMap { try? ChessGame(startFEN: fen, moves: [$0]).placement }
        let isPlayed = phase != .before
        BoardView(placement: (isPlayed ? after : Placement(fen: fen)) ?? .start, lastMove: isPlayed ? move : nil,
                  lit: phase == .shown ? lit : [], annotation: phase == .shown ? annotation : .none)
            .boardFrame()
            .task(id: isActive) { if isActive { await play() } }
    }

    private func play() async {
        guard !reduceMotion else {
            phase = .shown
            return
        }
        while let next = Phase(rawValue: phase.rawValue + 1) {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            phase = next
        }
    }
}

/// Du ziehst, und auf dem Brett leuchtet die Antwort.
private struct BoardPicture: View {
    var isActive: Bool

    var body: some View {
        MovePreview(fen: ChessGame.standardFEN, move: "e2e4", lit: Set(["e7", "e5"].compactMap { Square($0) }), isActive: isActive)
            .frame(width: 264, height: 264)
            .padding(.bottom, 24)
    }
}

/// Je stärker der Gegner, desto höher die Stufe.
private struct OpponentsPicture: View {
    private static let steps: [(level: StrengthLevel, piece: PieceKind, height: CGFloat)] = [(.beginner, .pawn, 56), (.hobby, .knight, 108), (.grandmaster, .king, 160)]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Self.steps, id: \.level) { step in
                VStack(spacing: 0) {
                    Image(Piece(.white, step.piece).imageName).resizable().scaledToFit().frame(width: 88, height: 88)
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

/// Ein Austausch, wie er in der Partie nach 1. e4 d5 2. Dg4 vorkommt.
private struct CoachPicture: View {
    var body: some View {
        VStack(spacing: 14) {
            CoachBubble(mood: .concerned) { text("Deine Dame steht auf g4 ungeschützt. Der Läufer kann sie schlagen.") }
            UserBubble(text: "Was wäre besser?")
            CoachBubble(mood: .pleased) { text("Mit dem Bauern auf d5 zu schlagen. Deine Dame bliebe in Sicherheit.") }
        }
        .foregroundStyle(Color.ink)
        .frame(height: 290)
    }

    private func text(_ text: String) -> some View { Text(text).fixedSize(horizontal: false, vertical: true) }
}

/// Damenopfer aus Morphys Opernpartie, gezeigt wie in der Auswertung.
private struct ReviewPicture: View {
    private static let fen = "4kb1r/p2n1ppp/4q3/4p1B1/4P3/1Q6/PPP2PPP/2KR4 w k - 0 16"
    private static let move = "b3b8"

    var isActive: Bool

    var body: some View {
        let move = ChessMove(uci: Self.move)
        MovePreview(fen: Self.fen, move: Self.move,
                    annotation: BoardAnnotation(arrows: move.map { [.init(from: $0.from, to: $0.to, tone: .good)] } ?? []), isActive: isActive)
            .frame(width: 252, height: 252)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) {
                if let wording = move.flatMap({ MoveWording($0, fen: Self.fen) }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Starker Zug").font(.subheadline.weight(.semibold)).foregroundStyle(Color.good)
                        MoveLabel(wording, detail: "Zug 16")
                    }
                    .foregroundStyle(Color.ink)
                    .frame(width: 268, alignment: .leading)
                    .padding(16)
                    .panel()
                    .padding(.bottom, 20)
                }
            }
    }
}

/// Das quer liegende iPhone als Uhr, darüber wem welche Hälfte gehört.
private struct ClockPicture: View {
    /// So groß ist die Uhr in der App, im Bild ist sie verkleinert.
    private static let screen = CGSize(width: 600, height: 288), scale: CGFloat = 0.52

    @State private var clock = Self.runningClock()

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ForEach(Side.allCases, id: \.self) { PieceTile(piece: Piece($0, .king), size: 64).frame(maxWidth: .infinity) }
            }
            HStack(spacing: 8) {
                ForEach(Side.allCases, id: \.self) { ClockFace(clock: clock, side: $0, name: $0 == .white ? "Weiß" : "Schwarz") }
            }
            .frame(width: Self.screen.width, height: Self.screen.height)
            .scaleEffect(Self.scale)
            .frame(width: Self.screen.width * Self.scale, height: Self.screen.height * Self.scale)
            .foregroundStyle(Color.ink)
            .padding(10)
            .background(.black, in: .rect(cornerRadius: 26, style: .continuous))
        }
        .padding(.bottom, 24)
    }

    private static func runningClock() -> GameClock {
        var clock = GameClock(control: TimeControl(minutes: 5), white: .seconds(48), black: .seconds(71))
        clock.run(.white, now: .now)
        return clock
    }
}
