import PlaySession
import SwiftUI

/// Der Text über dem Film. Feste Größe und feste Farben: In fremden Chats gelten die Einstellungen des Absenders nicht.
struct FilmCard: View {
    static let size = CGSize(width: 360, height: 450)

    /// Was gerade zu lesen ist. Gleiche Werte ergeben dasselbe Bild, das Video zeichnet es dann nur einmal.
    struct Moment: Hashable {
        var number: Int
        /// In Zwanzigsteln, feiner sieht man es beim Blenden nicht.
        var opening: Int
        /// Die Zugnummer geht ganz, bevor der Schlusstext kommt.
        var counting: Int
        var closing: Int

        init(film: GameFilm, time: Double) {
            let reel = film.reel
            func steps(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 20).rounded()) }
            number = reel.frame(at: time).number
            opening = steps((reel.style.opening - time) / 0.3)
            counting = steps(1 - (time - reel.settled) / 0.25)
            closing = steps((time - reel.settled - 0.3) / 0.4)
        }
    }

    var film: GameFilm
    var moment: Moment

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Text(film.players).font(.system(size: 17, weight: .semibold)).padding(.top, 24)
                Spacer()
            }
            VStack {
                Spacer()
                ZStack(alignment: .bottom) {
                    Text(film.teaser).font(.system(size: 30, weight: .bold)).padding(.bottom, 48).opacity(Double(moment.opening) / 20)
                    if moment.opening == 0, moment.number > 0 {
                        Text("Zug \(moment.number)").font(.system(size: 22, weight: .semibold)).monospacedDigit().padding(.bottom, 52)
                            .opacity(0.85 * Double(moment.counting) / 20)
                    }
                    ending.opacity(Double(moment.closing) / 20)
                }
            }
        }
        .foregroundStyle(Color(red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xEC / 255))
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private var ending: some View {
        VStack(spacing: 4) {
            Text(film.title).font(.system(size: 28, weight: .bold))
            Text(film.detail).font(.system(size: 17)).opacity(0.85)
            HStack(spacing: 24) {
                ForEach(film.facts, id: \.self) { fact in
                    VStack(spacing: 0) {
                        Text(fact.value).font(.system(size: 19, weight: .semibold)).monospacedDigit()
                        Text(fact.label).font(.system(size: 13)).opacity(0.8)
                    }
                }
            }
            .padding(.top, 8)
            Text(Self.appName).font(.system(size: 13, weight: .medium)).opacity(0.7).padding(.top, 6)
        }
        .padding(.bottom, 14)
    }

    private static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}
