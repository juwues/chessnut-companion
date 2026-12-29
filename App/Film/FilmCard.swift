import PlaySession
import SwiftUI

/// Der Text über dem Film. Feste Größe und feste Farben: In fremden Chats gelten die Einstellungen des Absenders nicht.
/// Das große Wort im Schlussbild fehlt hier, es liegt als Gegenstand in der `TableScene`.
struct FilmCard: View {
    static let size = CGSize(width: 360, height: 450)

    /// Was gerade zu lesen ist. Gleiche Werte ergeben dasselbe Bild, das Video zeichnet es dann nur einmal.
    struct Moment: Hashable {
        var number: Int
        /// In Zwanzigsteln, feiner sieht man es beim Blenden nicht.
        var opening: Int
        var counting: Int
        /// Zugnummer und Spieler gehen ganz, bevor der Schlusstext kommt.
        var playing: Int
        /// Der Schlusstext kommt nach dem großen Wort, Zeile für Zeile.
        var timing: Int
        var detail: Int

        init(film: GameFilm, time: Double) {
            let frame = film.reel.frame(at: time), settled = film.reel.settled
            func steps(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 20).rounded()) }
            number = frame.number
            // Bleibt über den ersten Zügen stehen, denn zum Lesen braucht es länger als die Ruhe davor.
            opening = steps((min(2.2, film.reel.climax) - time) / 0.2)
            playing = steps(1 - (time - settled - 0.35) / 0.2)
            counting = opening > 0 ? 0 : playing
            timing = steps((frame.finale - 0.35) / 0.45)
            detail = steps((frame.finale - 0.47) / 0.45)
        }
    }

    var film: GameFilm
    var moment: Moment

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Text(film.players).font(.system(size: 17, weight: .semibold)).opacity(share(moment.playing))
                .frame(maxHeight: .infinity, alignment: .top)
            Text(film.teaser).font(Self.poster(40)).padding(.bottom, 20).opacity(share(moment.opening))
            if moment.number > 0 {
                Text("Zug \(moment.number)").font(Self.poster(40)).monospacedDigit().padding(.bottom, 20).opacity(share(moment.counting))
            }
            ending
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .foregroundStyle(Color(red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xEC / 255))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private var ending: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(film.timing).font(Self.poster(34))
                Spacer(minLength: 16)
                Text(Self.appName).font(.system(size: 13, weight: .semibold)).opacity(0.75)
            }
            .rising(share(moment.timing))
            VStack(alignment: .leading, spacing: 3) {
                Text(film.detail).font(.system(size: 15, weight: .medium))
                if let note = film.note { Text(note).font(.system(size: 13, weight: .medium)).opacity(0.75) }
            }
            .rising(share(moment.detail))
        }
    }

    private func share(_ steps: Int) -> Double { Double(steps) / 20 }

    /// Dieselbe Schrift wie das große Wort auf dem Tisch (`TableScene.Lettering`).
    private static func poster(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.condensed) }

    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}

private extension View {
    /// Kommt von unten an seinen Platz, erst schnell, dann ruhig.
    func rising(_ progress: Double) -> some View {
        opacity(min(progress * 1.5, 1)).offset(y: 18 * pow(1 - progress, 3))
    }
}
