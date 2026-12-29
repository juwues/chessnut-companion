import ChessDomain
import SwiftUI

/// Die laufende Partie auf dem Sperrbildschirm: oben, was zu tun ist oder wer dran ist, darunter die Schachuhr.
struct LiveGameView: View {
    var game: LiveGame
    /// iOS hat gemerkt, dass die Bedenkzeit um ist. Die App erfährt es erst mit dem nächsten Signal vom Brett.
    var isTimeUp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let piece = game.piece, !isTimeUp { PieceTile(piece: piece, size: 44) }
                LiveGameText(game: game, isTimeUp: isTimeUp)
            }
            LiveClocks(game: game, isTimeUp: isTimeUp)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .foregroundStyle(Color.ink)
        // iOS schneidet bei 160 Punkten Höhe ab. Mit größerer Schrift fehlte ein Stück der Uhr.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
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

/// Beide Uhren nebeneinander, auf beiden Seiten gleich große Ziffern.
struct LiveClocks: View {
    var game: LiveGame
    var isTimeUp = false

    var body: some View {
        // Ab einer Stunde sind die Zeiten so lang, dass sonst die Namen nicht mehr daneben passen.
        let font = game.players.contains { $0.time.isLong } ? Font.headline : .title3.weight(.semibold)
        HStack(spacing: 8) {
            ForEach(game.players, id: \.side) { LiveClock(player: $0, font: font, isTimeUp: isTimeUp) }
        }
    }
}

/// Eine Hälfte der Uhr. Wie auf der großen erkennt man an der gefüllten Fläche, wer am Zug ist.
struct LiveClock: View {
    var player: LiveGame.Player
    var font: Font
    var isTimeUp = false

    private var isRunning: Bool { player.time.isRunning }

    var body: some View {
        HStack(spacing: 6) {
            SideDot(side: player.side)
            // Ohne `Spacer`, der brächte einen weiteren Abstand mit.
            Text(player.name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
            LiveTime(time: player.time).font(font).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10)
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
        case .down(let end): ticking(Text(timerInterval: min(.now, end)...end, countsDown: true), isLong: time.isLong)
        case .up(let start): ticking(Text(timerInterval: start...Date.distantFuture, countsDown: false), isLong: time.isLong)
        }
    }

    private func ticking(_ text: Text, isLong: Bool) -> some View {
        Text(isLong ? "0:00:00" : "00:00")
            .monospacedDigit()
            .hidden()
            // Überschreitet sie bei angehaltener App die Stunde, werden die Ziffern kleiner statt abgeschnitten.
            .overlay(alignment: .trailing) { text.monospacedDigit().multilineTextAlignment(.trailing).minimumScaleFactor(0.6) }
    }
}

private extension LiveGame.Time {
    /// Mit Stunden, also „1:02:05“.
    var isLong: Bool {
        switch self {
        case .stopped(let text): text.count > 5
        case .down(let end): end.timeIntervalSinceNow >= 3600
        case .up(let start): start.timeIntervalSinceNow <= -3600
        }
    }
}
