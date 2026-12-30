import ChessDomain
import PlaySession
import SwiftUI

/// Ein ausprobierter Zug und wie es weitergehen könnte, als Karte auf dem Zug der Partie. Der schaut dahinter hervor und führt zurück.
struct TrialCard: View {
    // Werte statt `MoveExplorer`: Geht die Karte, ist der schon wieder bei der Partie, und sie zeigte beim Ausblenden kurz deren Zug.
    var move: PlayedMove?
    var line: MoveExplorer.Line
    /// Die Karte steht für den Zug dahinter. Sonst geht es von dort aus weiter.
    var replacesOrigin: Bool
    var winChance: Double?
    var playedWinChance: Double?
    /// Was von hier aus in der Partie geschah.
    var continuation: MoveWording?
    /// Der Zug der Partie, zu dem es zurückgeht. `nil`: Es geht an den Anfang.
    var origin: MoveWording?
    /// Wie der Anfang heißt.
    var start: String
    /// Zu zweit wird vorgelesen, wessen Gewinnchance gemeint ist.
    var name: String?
    var follow: (Int) -> Void
    var goBack: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme

    /// So weit reicht der Zug der Partie unter die Karte. Mehr als ihre Rundung, sonst schaute der Grund durch.
    private static let tuck: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            back.padding(.horizontal, 12)
            card.padding(.horizontal, -8)
        }
        // Beim Einblenden schiene sonst der Zug dahinter durch die Karte.
        .compositingGroup()
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, goBack)
    }

    private var back: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18, style: .continuous)
        let title = origin == nil ? "Zurück zur \(start)" : "Zurück zum gespielten Zug"
        return Button(action: goBack) {
            HStack(spacing: 8) {
                ReturnLabel(title).fontWeight(.semibold)
                Spacer(minLength: 0)
                // Bei sehr großer Schrift zählt die Breite für die Wörter.
                if let origin, !typeSize.isAccessibilitySize { Text(origin.notation).foregroundStyle(Color.inkMuted) }
            }
            .font(.subheadline)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
            .frame(maxWidth: .infinity, minHeight: 41)
            .background { shape.fill(Color.stage).strokeBorder(Color.hairline, lineWidth: 1).padding(.bottom, -Self.tuck) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(origin?.text ?? "")
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            if let move {
                let wording = MoveWording(move)
                MoveHeadline(piece: wording.piece, title: wording.text, detail: detail(wording)) { comparison }
                    .padding(.horizontal, 12)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("gezeigter-zug")
            }
            LineStrip(line: line, select: follow)
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        // Die Zugfolge rollt bis an den Rand der Karte und nicht darüber hinaus.
        .clipShape(shape)
        // Im Dunkeln ist ein Schatten nicht zu sehen, dort hebt sich die Karte durch eine hellere Fläche ab.
        .background { shape.fill(.white.opacity(colorScheme == .dark ? 0.07 : 0)) }
        .background { shape.softSurface(shadow: 0.16) }
    }

    /// Steht die Karte für den Zug dahinter, genügt der Vergleich der Zahlen. Geht es von dort aus weiter, steht dabei, was die Partie stattdessen brachte.
    private func detail(_ wording: MoveWording) -> String {
        guard line.current == 0, !replacesOrigin, let continuation else { return wording.notationWithCheck }
        return "\(wording.notation) statt \(continuation.notation)"
    }

    @ViewBuilder private var comparison: some View {
        if replacesOrigin, let now = winChance.map({ Int($0.rounded()) }), let before = playedWinChance.map({ Int($0.rounded()) }), now != before {
            Text("\(Text("\(now) %").fontWeight(.semibold).foregroundStyle(Color.ink)) statt \(before) %")
                .foregroundStyle(Color.inkMuted)
                .monospacedDigit()
                .accessibilityLabel("Gewinnchance\(name.map { " für \($0)" } ?? "") \(now) statt \(before) Prozent")
        }
    }
}

/// Figur, Zug in Worten und eine leise Zeile dazu, rechts darin das Wichtigste.
struct MoveHeadline<Badge: View>: View {
    var piece: Piece
    var title: String
    var detail: String
    @ViewBuilder var badge: Badge
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        HStack(spacing: 12) {
            PieceTile(piece: piece, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                line {
                    Text(detail).foregroundStyle(Color.inkMuted)
                    if !isLarge { Spacer(minLength: 0) }
                    badge
                }
                .font(.subheadline)
            }
            .lineLimit(isLarge ? nil : 1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Zugfolge zum Antippen: wo man in der ausprobierten Variante steht und wie es weitergehen könnte.
private struct LineStrip: View {
    var line: MoveExplorer.Line
    var select: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Array(line.moves.enumerated()), id: \.offset) { index, move in
                        if index == 0 || move.side == .white {
                            Text(move.side == .white ? "\(move.number)." : "\(move.number)…").foregroundStyle(Color.inkMuted).accessibilityHidden(true)
                        }
                        let isShown = index == line.current
                        Button { select(index) } label: {
                            Text(GermanNotation.display(move.san))
                                .fontWeight(.semibold)
                                // In Schriftfarbe wie in der Zugliste: Sechs grüne Züge nähmen der Auswahl das Gewicht.
                                .foregroundStyle(isShown ? Color.action : .ink)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 44, minHeight: 34)
                                .marked(isShown)
                                // Die Markierung hält Abstand zum Zug darüber, tippen lässt sich trotzdem die ganze Höhe.
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(MoveWording(move).text)
                        .accessibilityAddTraits(isShown ? .isSelected : [])
                        .id(index)
                    }
                }
                .monospacedDigit()
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .onChange(of: line.current) { _, current in if let current { withAnimation(reduceMotion ? nil : .page) { reader.scrollTo(current, anchor: .center) } } }
        }
    }
}

extension MoveWording {
    var notationWithCheck: String { isCheckmate ? "\(notation), Schachmatt" : isCheck ? "\(notation), Schach" : notation }
}

extension AnyTransition {
    /// Die Karte kommt von unten und legt sich auf den Zug der Partie, zurück geht sie denselben Weg.
    static func trial(isCalm: Bool) -> AnyTransition {
        // Nicht weiter als der Abstand zu den Kacheln, sonst schöbe sie sich darunter hervor.
        let slide = AnyTransition.offset(y: isCalm ? 0 : 8).combined(with: .opacity)
        return .asymmetric(insertion: slide.animation(.page.delay(0.1)), removal: slide.animation(.fade))
    }
}
