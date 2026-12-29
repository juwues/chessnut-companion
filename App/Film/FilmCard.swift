import PlaySession
import SwiftUI

/// Der Text über dem Film. Feste Größe und feste Farben: In fremden Chats gelten die Einstellungen des Absenders nicht.
/// Am Ende steht das Ergebnis auf einer hellen Karte. Dieses letzte Bild wird auch als eigenes Bild geteilt.
struct FilmCard: View {
    static let size = CGSize(width: 360, height: 450)

    /// Was gerade zu lesen ist. Gleiche Werte ergeben dasselbe Bild, das Video zeichnet es dann nur einmal.
    struct Moment: Hashable {
        var number: Int
        /// In Zwanzigsteln, feiner sieht man es beim Blenden nicht.
        var opening: Int
        /// Die Zugnummer geht ganz, bevor die Karte kommt.
        var counting: Int
        var closing: Int

        init(film: GameFilm, time: Double) {
            let frame = film.reel.frame(at: time)
            func steps(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 20).rounded()) }
            number = frame.number
            // Bleibt über den ersten Zügen stehen, denn zum Lesen braucht es länger als die Ruhe davor.
            opening = steps((min(2.2, film.reel.climax) - time) / 0.2)
            counting = opening > 0 ? 0 : steps(1 - (time - film.reel.settled - 0.35) / 0.2)
            closing = steps(frame.finale / 0.5)
        }
    }

    var film: GameFilm
    var moment: Moment

    var body: some View {
        ZStack(alignment: .bottom) {
            Text(film.players).font(.system(size: 15, weight: .semibold)).padding(.top, 18)
                .frame(maxHeight: .infinity, alignment: .top)
            ZStack {
                Text(film.teaser).font(.system(size: 28, weight: .bold)).opacity(share(moment.opening))
                if moment.number > 0 {
                    Text("Zug \(moment.number)").font(.system(size: 22, weight: .semibold)).monospacedDigit().opacity(share(moment.counting))
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 44)
            result
                .opacity(min(share(moment.closing) * 2, 1))
                .offset(y: 40 * pow(1 - share(moment.closing), 3))
        }
        .foregroundStyle(Color(red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xEC / 255))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(film.title).font(.system(size: 26, weight: .bold)).foregroundStyle(Self.ink)
            Text(film.detail).font(.system(size: 14, weight: .medium)).padding(.top, 2)
            HStack(alignment: .lastTextBaseline, spacing: 22) {
                ForEach(film.facts, id: \.self) { fact in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fact.value).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(Self.ink)
                        Text(fact.label).font(.system(size: 11, weight: .medium))
                    }
                }
                Spacer(minLength: 0)
                Text(Self.appName).font(.system(size: 11, weight: .semibold))
            }
            .padding(.top, film.facts.isEmpty ? 8 : 12)
        }
        .foregroundStyle(Self.quietInk)
        .padding(.horizontal, 21)
        .padding(.vertical, 16)
        .background(Self.paper, in: .rect(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 12)
        .padding(.bottom, 14)
    }

    private func share(_ steps: Int) -> Double { Double(steps) / 20 }

    private static let paper = Color(red: 0xFB / 255, green: 0xF9 / 255, blue: 0xF4 / 255)
    private static let ink = Color(red: 0x1C / 255, green: 0x1B / 255, blue: 0x19 / 255)
    private static let quietInk = Color(red: 0x65 / 255, green: 0x62 / 255, blue: 0x5B / 255)

    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}
