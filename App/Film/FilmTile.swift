import PlaySession
import SwiftUI

/// Bietet nach der Partie ihren Film an, mit dem Schlussbild als Vorgeschmack.
struct FilmTile: View {
    var record: GameRecord
    var action: () -> Void

    @State private var still: CGImage?

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Rectangle().fill(.felt)
                    if let still { Image(decorative: still, scale: 3).resizable().transition(.opacity) }
                    Image(systemName: "play.fill").font(.footnote).foregroundStyle(.white).padding(8).background(.black.opacity(0.45), in: .circle)
                }
                .aspectRatio(FilmCard.size, contentMode: .fit)
                .frame(width: 88)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Partie als Film").font(.headline).foregroundStyle(Color.ink)
                    Text("Im Zeitraffer ansehen und mit Freunden teilen").font(.subheadline).foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .outlined()
        }
        .buttonStyle(PressStyle())
        .task(id: record.id) {
            guard let film = GameFilm(record: record, showsStats: false, showsRemoteName: false), let exporter = try? await FilmExporter(film: film) else { return }
            let image = try? await exporter.still(at: film.reel.duration)
            withAnimation(.fade) { still = image }
        }
    }
}
