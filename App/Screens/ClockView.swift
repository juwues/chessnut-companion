import ChessDomain
import PlaySession
import SwiftUI

/// Große Schachuhr für das quer liegende Telefon. Was man sonst vom Partie-Bildschirm braucht, steht in einer Zeile darunter.
struct ClockView: View {
    let session: GameSession
    /// Steht links, normalerweise du selbst.
    @Binding var left: Side
    var status: String
    /// Was am echten Brett zu tun ist.
    var instruction: String?
    var showBoard: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach([left, left.opposite], id: \.self) { side in
                    ClockFace(clock: session.clock, side: side, name: session.name(of: side), lastMove: lastMove(of: side))
                }
            }
            HStack(spacing: 16) {
                message.frame(maxWidth: .infinity, alignment: .leading)
                tools
            }
            .padding(.leading, 8)
        }
        .padding(.vertical, 8)
        .screen()
    }

    /// Steht der Zug schon als Anweisung fürs echte Brett da, reicht das.
    private func lastMove(of side: Side) -> MoveWording? {
        guard instruction == nil, let last = session.game.lastMove, last.side == side else { return nil }
        return MoveWording(last)
    }

    // MARK: - Zeile darunter

    @ViewBuilder private var message: some View {
        if let text = session.record.resultText {
            line("\(status): \(text)")
        } else if let instruction {
            line(instruction)
        } else if let note = session.nearby?.contactNote {
            line(note.title)
        } else if session.remote?.offer != nil {
            HStack(spacing: 16) {
                line("Dein Gegner schlägt etwas vor")
                Button("Ansehen", action: showBoard).buttonStyle(.compact).fixedSize()
            }
        } else if let talk = session.talk, let teaser = talk.teaser {
            HStack(spacing: 8) {
                CoachFigure(mood: .concerned)
                // Zu zweit muss klar sein, wer gemeint ist.
                Text(session.isTwoPlayer ? "Für \(session.name(of: talk.side)): \(teaser)" : teaser).font(.subheadline).lineLimit(3).minimumScaleFactor(0.8)
                Button("Ansehen") {
                    session.openTalk()
                    showBoard()
                }
                .buttonStyle(.compact)
                .fixedSize()
            }
        } else if session.isClockHeld {
            line("Uhr angehalten")
        } else if session.remote != nil {
            line(session.game.moves.count < 2 ? "\(status). Die Uhr startet, wenn beide gezogen haben." : status)
        } else if session.game.moves.isEmpty {
            line("\(status). Die Uhr startet mit dem ersten Zug.")
        } else {
            line(status)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8).accessibilityIdentifier("uhr-status")
    }

    private var tools: some View {
        HStack(spacing: 8) {
            ToolButton(title: "Zum Brett", icon: Image(.screenBoard), action: showBoard)
            // Sitzt der Gegner an einem anderen Gerät, lässt sie sich nicht anhalten.
            if !session.isEnded, session.remote == nil {
                if session.isClockHeld {
                    ToolButton(title: "Weiter", symbol: "play.fill") { session.releaseClock() }
                } else {
                    ToolButton(title: "Anhalten", symbol: "pause.fill", isEnabled: session.clock.running != nil) { session.holdClock() }
                }
            }
            ToolButton(title: "Tauschen", symbol: "arrow.left.arrow.right") { left = left.opposite }
                .accessibilityLabel("Seiten tauschen")
        }
        // Wie die Werkzeuge unter dem Brett: Die Schrift wächst nur, solange alle Beschriftungen gleich groß bleiben.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: 320)
    }
}

/// Eine Hälfte der Uhr. Wer am Zug ist, erkennt man an der gefüllten Fläche.
struct ClockFace: View {
    var clock: GameClock
    var side: Side
    var name: String
    var lastMove: MoveWording?

    private var isRunning: Bool { clock.running == side }

    var body: some View {
        TickingClock(clock: clock, side: side) { reading, isLow in
            // Ist die Partie so zu Ende gegangen, sieht man auch von Weitem, wessen Zeit um ist.
            let isUrgent = isLow && (isRunning || reading == .zero)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    SideDot(side: side)
                    Text(name).font(.title3.weight(.semibold))
                }
                GeometryReader { proxy in
                    let text = clock.text(for: reading)
                    Text(text)
                        .font(.system(size: digitSize(in: proxy.size), weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                Text(lastMove?.text ?? " ").font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(isUrgent ? Color.ground : isRunning ? .white : Color.ink)
            .background {
                let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
                if isUrgent { shape.fill(Color.blunder) } else if isRunning { Color.clear.raised(.active, in: shape) } else { shape.fill(Color.surface) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isRunning ? "\(name), am Zug" : name)
            .accessibilityValue([GameClock.spoken(reading), lastMove?.text].compactMap(\.self).joined(separator: ", "))
            .accessibilityIdentifier("uhr-\(side.rawValue)")
        }
    }

    /// So groß wie möglich, aber auf beiden Seiten gleich und mit Bedenkzeit die ganze Partie über: Platz bekommt die volle Zeit.
    /// Die Schrift folgt deshalb dem Platz statt der eingestellten Textgröße.
    private func digitSize(in size: CGSize) -> CGFloat {
        let full = Duration.seconds((clock.control?.minutes ?? 0) * 60)
        let widest: CGFloat = ([full] + Side.allCases.map { clock.reading($0, now: .now) }).map { reading in
            clock.text(for: reading).reduce(CGFloat.zero) { $0 + ($1.isNumber ? 0.66 : 0.32) }
        }.max() ?? 1
        return min(size.height * 0.9, size.width / widest)
    }
}

/// Kleine Restzeit neben dem Namen, nur bei Partien mit Bedenkzeit.
struct ClockLabel: View {
    var clock: GameClock
    var side: Side

    var body: some View {
        if clock.control != nil {
            TickingClock(clock: clock, side: side) { reading, isLow in
                Text(clock.text(for: reading))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isLow ? Color.blunder : clock.running == side ? Color.ink : .inkMuted)
                    .accessibilityLabel("Restzeit")
                    .accessibilityValue(GameClock.spoken(reading))
            }
        }
    }
}

/// Zeichnet nur neu, solange eine Uhr läuft. Beide Seiten zusammen, damit ihre Ziffern gleich groß bleiben.
private struct TickingClock<Content: View>: View {
    var clock: GameClock
    var side: Side
    @ViewBuilder var content: (Duration, _ isLow: Bool) -> Content

    var body: some View {
        let isTight = clock.isLow(side, now: .now) && clock.running == side
        TimelineView(.animation(minimumInterval: isTight ? 0.05 : 0.2, paused: clock.running == nil)) { _ in
            let now = ContinuousClock.now
            content(clock.reading(side, now: now), clock.isLow(side, now: now))
        }
    }
}

/// Zeile in der Liste einer neuen Partie.
struct TimeControlRow: View {
    @Binding var selection: TimeControl?
    var options: [TimeControl?] = [nil] + TimeControl.presets.map(Optional.some)

    var body: some View {
        ChoiceRow(title: "Bedenkzeit", options: options, selection: $selection) { $0.shortTitle } menuTitle: { $0.title }
    }
}

extension TimeControl? {
    var title: String {
        guard let self else { return "Ohne Limit" }
        return self.increment == 0 ? "\(self.minutes) Minuten" : "\(self.minutes) Min. + \(self.increment) Sek. je Zug"
    }

    /// Für eine Zeile, in der links noch „Bedenkzeit“ steht.
    var shortTitle: String {
        guard let self, self.increment > 0 else { return title }
        return "\(self.minutes) Min. + \(self.increment) Sek."
    }
}
