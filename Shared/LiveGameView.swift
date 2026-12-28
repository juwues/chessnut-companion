import ChessDomain
import SwiftUI

/// Die laufende Partie auf dem Sperrbildschirm: oben, was zu tun ist oder wer dran ist, darunter die Schachuhr.
struct LiveGameView: View {
    var game: LiveGame
    /// iOS hat gemerkt, dass die Bedenkzeit um ist. Die App erfährt es erst mit dem nächsten Signal vom Brett.
    var isTimeUp = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                // Bei sehr großer Schrift zählt die Breite für die Wörter.
                if let piece = game.piece, !isTimeUp, !typeSize.isAccessibilitySize { PieceTile(piece: piece, size: 44) }
                LiveGameText(game: game, isTimeUp: isTimeUp)
            }
            HStack(spacing: 8) {
                ForEach(game.players, id: \.side) { LiveClock(player: $0, isTimeUp: isTimeUp) }
            }
        }
        .padding(16)
        .foregroundStyle(Color.ink)
        // Höher als 160 Punkte zeigt iOS nichts, was darüber hinausgeht.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Titel und Satz, auf dem Sperrbildschirm und in der ausgeklappten Dynamic Island.
struct LiveGameText: View {
    var game: LiveGame
    var isTimeUp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(isTimeUp ? "Zeit abgelaufen" : game.title)
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail = isTimeUp ? "Öffne die App für das Ergebnis." : game.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.inkMuted)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Eine Hälfte der Uhr. Wie auf der großen erkennt man an der gefüllten Fläche, wer am Zug ist.
struct LiveClock: View {
    var player: LiveGame.Player
    var isTimeUp = false

    private var isRunning: Bool { player.time.isRunning }

    var body: some View {
        HStack(spacing: 8) {
            SideDot(side: player.side)
            Text(player.name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            LiveTime(time: player.time).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(isRunning && isTimeUp ? Color.ground : isRunning ? .white : Color.ink)
        .background(isRunning && isTimeUp ? Color.blunder : isRunning ? Color.active : Color.surface, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(isRunning ? "Am Zug" : "")
    }
}

/// Läuft von selbst weiter, solange die Uhr läuft.
struct LiveTime: View {
    var time: LiveGame.Time

    var body: some View {
        switch time {
        case .stopped(let text): Text(text).monospacedDigit()
        // iOS gibt einem laufenden Text so viel Platz, wie er je brauchen könnte. Die Vorlage hält ihn so schmal wie eine stehende Zeit.
        case .down(let end): ticking(Text(timerInterval: min(.now, end)...end, countsDown: true), isLong: end.timeIntervalSinceNow >= 3600)
        case .up(let start): ticking(Text(timerInterval: start...Date.distantFuture, countsDown: false), isLong: start.timeIntervalSinceNow <= -3600)
        }
    }

    private func ticking(_ text: Text, isLong: Bool) -> some View {
        Text(isLong ? "0:00:00" : "00:00")
            .monospacedDigit()
            .hidden()
            .overlay(alignment: .trailing) { text.monospacedDigit().multilineTextAlignment(.trailing) }
    }
}
