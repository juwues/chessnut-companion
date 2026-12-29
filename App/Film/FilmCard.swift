import PlaySession
import SwiftUI

/// Der Text über dem Film. Feste Größe und feste Farben: In fremden Chats gelten die Einstellungen des Absenders nicht.
/// Am Ende steht das Ergebnis auf einer dunklen, durchsichtigen Fläche. Sie gehört zur `TableScene`, weil das Brett darüber ragt.
/// Dieses letzte Bild wird auch als eigenes Bild geteilt.
struct FilmCard: View {
    static let size = CGSize(width: 360, height: 450)
    /// Zwischen Text und Rand der Fläche ist rundum gleich viel Platz, oben ab den Großbuchstaben, unten bis zur Grundlinie gemessen.
    private static let inset = 21.0, margin = 11.0

    /// Die Fläche unter dem Ergebnis, in Anteilen des Bildes.
    static func panel(for film: GameFilm) -> CGRect {
        let height = (film.facts.isEmpty ? 40 : 91) + 2 * inset
        return CGRect(x: margin / size.width, y: 1 - (margin + height) / size.height, width: 1 - 2 * margin / size.width, height: height / size.height)
    }

    /// Was gerade zu lesen ist. Gleiche Werte ergeben dasselbe Bild, das Video zeichnet es dann nur einmal.
    struct Moment: Hashable {
        var number: Int
        /// In Zwanzigsteln, feiner sieht man es beim Blenden nicht.
        var opening: Int
        /// Die Zugnummer geht ganz, bevor das Ergebnis kommt.
        var counting: Int
        /// Das Ergebnis kommt nach der Fläche, Zeile für Zeile.
        var title: Int
        var detail: Int
        var facts: Int

        init(film: GameFilm, time: Double) {
            let frame = film.reel.frame(at: time)
            func steps(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 20).rounded()) }
            number = frame.number
            // Bleibt über den ersten Zügen stehen, denn zum Lesen braucht es länger als die Ruhe davor.
            opening = steps((min(2.2, film.reel.climax) - time) / 0.2)
            counting = opening > 0 ? 0 : steps(1 - (time - film.reel.settled - 0.35) / 0.2)
            title = steps((frame.finale - 0.2) / 0.4)
            detail = steps((frame.finale - 0.28) / 0.4)
            facts = steps((frame.finale - 0.36) / 0.4)
        }
    }

    var film: GameFilm
    var moment: Moment

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 12) {
                Text("\(film.owner) in").font(.system(size: 13, weight: .medium)).foregroundStyle(Self.quietInk)
                sign
            }
            .padding(.top, 14)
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
        }
        .foregroundStyle(Self.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, Self.margin)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    /// Aus welcher App die Partie kommt, als Schild mit einer dicken Kante, das man anfassen möchte.
    private var sign: some View {
        HStack(spacing: 10) {
            Image("FilmIcon").resizable().frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 9.5, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.appName).font(.system(size: 19, weight: .bold))
                Text("der Schach-App mit Coach").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Self.quietInk)
            }
        }
        .padding(6)
        .padding(.trailing, 11)
        .background {
            let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
            ZStack {
                shape.fill(Self.signEdge).offset(y: 2).shadow(color: .black.opacity(0.4), radius: 7, y: 6)
                shape.fill(LinearGradient(colors: [Self.signTop, Self.signBottom], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
            }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(film.title).font(.system(size: 26, weight: .bold)).foregroundStyle(Self.ink).rising(share(moment.title))
            Text(film.detail).font(.system(size: 14, weight: .medium)).padding(.top, 2).rising(share(moment.detail))
            if !film.facts.isEmpty {
                HStack(spacing: 34) {
                    ForEach(film.facts, id: \.self) { fact in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fact.value).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(Self.ink)
                            Text(fact.label).font(.system(size: 11, weight: .medium))
                        }
                    }
                }
                .padding(.top, 12)
                .rising(share(moment.facts))
            }
        }
        .foregroundStyle(Self.quietInk)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.inset)
        .padding(.bottom, Self.margin + Self.inset - 3)
    }

    private func share(_ steps: Int) -> Double { Double(steps) / 20 }

    private static let ink = Color(red: 0xFB / 255, green: 0xF9 / 255, blue: 0xF4 / 255)
    private static let quietInk = Color(red: 0xDF / 255, green: 0xE7 / 255, blue: 0xDC / 255)

    private static let signTop = Color(red: 0x24 / 255, green: 0x38 / 255, blue: 0x2D / 255)
    private static let signBottom = Color(red: 0x18 / 255, green: 0x28 / 255, blue: 0x1F / 255)
    private static let signEdge = Color(red: 0x0D / 255, green: 0x17 / 255, blue: 0x11 / 255)

    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}

private extension View {
    /// Kommt von unten an seinen Platz, erst schnell, dann ruhig.
    func rising(_ progress: Double) -> some View {
        opacity(min(progress * 1.5, 1)).offset(y: 14 * pow(1 - progress, 3))
    }
}
