import ChessDomain
import PlaySession
import SwiftUI

// Bilder oben in Fenstern, die sonst nur Text zeigten. Sie bestehen aus den Bausteinen der App, die Aussage steht immer im Text darunter.

/// Ein Gerät als Rahmen, darin, wer davor sitzt.
struct DevicePicture: View {
    var kings: [Side]
    var width: CGFloat = 34

    var body: some View {
        VStack(spacing: width * 0.06) {
            ForEach(kings, id: \.self) { PieceTile(piece: Piece($0, .king), size: width * 0.65) }
        }
        .frame(width: width, height: width * 1.65)
        .overlay { RoundedRectangle(cornerRadius: width * 0.235, style: .continuous).strokeBorder(Color.inkMuted, lineWidth: max(2, width * 0.04)) }
        .accessibilityHidden(true)
    }
}

/// Zwei Geräte und dazwischen, was sie verbindet. Solange sie sich suchen, bewegt sich das Zeichen.
struct DevicePairPicture: View {
    var symbol: String
    var isConnection = true
    var isSearching = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 20) {
            DevicePicture(kings: [.white], width: 72)
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(isConnection ? Color.connection : .inkMuted)
                .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: isSearching && !reduceMotion)
                .frame(width: 48)
            DevicePicture(kings: [.black], width: 72)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// Der Coach neben einem Brett: Er sieht sich deine Partien an.
struct CoachedBoardPicture: View {
    private static let placement = Placement(fen: "r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R") ?? .start

    var body: some View {
        BoardView(placement: Self.placement, bottom: .white)
            .boardFrame(rim: 6)
            .frame(width: 176, height: 176)
            .overlay(alignment: .bottomTrailing) {
                CoachFigure(size: 72)
                    .background(Color.ground, in: Circle().inset(by: -5))
                    .offset(x: 36, y: 12)
            }
            // Beide zusammen stehen mittig, nicht das Brett allein.
            .padding(.trailing, 36)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(true)
    }
}

/// Das quer liegende Gerät als große Schachuhr.
struct ClockPicture: View {
    /// So groß ist die Uhr in der App, im Bild ist sie verkleinert.
    private static let screen = CGSize(width: 600, height: 300), scale: CGFloat = 0.52

    @State private var clock = Self.runningClock()

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Side.allCases, id: \.self) { ClockFace(clock: clock, side: $0, name: $0.title) }
        }
        .frame(width: Self.screen.width, height: Self.screen.height)
        .scaleEffect(Self.scale)
        .frame(width: Self.screen.width * Self.scale, height: Self.screen.height * Self.scale)
        .foregroundStyle(Color.ink)
        .padding(10)
        .background(.black, in: .rect(cornerRadius: 26, style: .continuous))
        .accessibilityHidden(true)
    }

    private static func runningClock() -> GameClock {
        var clock = GameClock(control: TimeControl(minutes: 5), white: .seconds(48), black: .seconds(71))
        clock.run(.white, now: .now)
        return clock
    }
}
