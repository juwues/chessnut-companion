import PlaySession
import SwiftUI

/// Der Text über dem Film. Feste Größe und feste Farben: In fremden Chats gelten die Einstellungen des Absenders nicht.
/// Am Ende steht das Ergebnis auf einer fast durchsichtigen Fläche. Sie gehört zur `TableScene`, weil das Brett darüber ragt.
/// Dieses letzte Bild wird auch als eigenes Bild geteilt.
struct FilmCard: View {
    static let size = CGSize(width: 360, height: 450)
    /// Die Fläche unter dem Ergebnis, in Anteilen des Bildes.
    static let panel = CGRect(x: 14 / size.width, y: 258 / size.height, width: 332 / size.width, height: 178 / size.height)

    /// Was gerade zu lesen ist. Gleiche Werte ergeben dasselbe Bild, das Video zeichnet es dann nur einmal.
    struct Moment: Hashable {
        var number: Int
        /// In Zwanzigsteln, feiner sieht man es beim Blenden nicht.
        var opening: Int
        /// Die Zugnummer geht ganz, bevor das Ergebnis kommt.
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
            Text("\(film.owner) in \(Text(Self.appName).fontWeight(.bold).foregroundStyle(Self.ink)), der Schach-App mit Coach")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Self.quietInk).padding(.top, 17)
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
                .offset(y: 16 * pow(1 - share(moment.closing), 3))
        }
        .foregroundStyle(Self.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(film.title).font(.system(size: 26, weight: .bold)).foregroundStyle(Self.ink)
            Text(film.detail).font(.system(size: 14, weight: .medium)).padding(.top, 2)
            HStack(spacing: 34) {
                ForEach(film.facts, id: \.self) { fact in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fact.value).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(Self.ink)
                        Text(fact.label).font(.system(size: 11, weight: .medium))
                    }
                }
            }
            .padding(.top, 12)
        }
        .foregroundStyle(Self.quietInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 21)
        .padding(.bottom, 30)
    }

    private func share(_ steps: Int) -> Double { Double(steps) / 20 }

    private static let ink = Color(red: 0xFB / 255, green: 0xF9 / 255, blue: 0xF4 / 255)
    private static let quietInk = Color(red: 0xDF / 255, green: 0xE7 / 255, blue: 0xDC / 255)

    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}
