import PlaySession
import SwiftUI

/// Bietet nach der Partie an, sie zu teilen, mit dem Schlussbild als Vorgeschmack.
struct FilmTile: View {
    var record: GameRecord
    /// So lange wartet das Standbild. Es entsteht in 3D und brächte sonst ins Stocken, was sich gerade bewegt.
    var delay = Duration.zero
    var action: () -> Void

    @State private var still: CGImage?

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Image(.introFilm).resizable()
                    if let still { Image(decorative: still, scale: 3).resizable().transition(.opacity) }
                    Image(systemName: "play.fill").font(.footnote).foregroundStyle(.white).padding(8).background(.black.opacity(0.45), in: .circle)
                }
                .aspectRatio(FilmCard.size, contentMode: .fit)
                .frame(width: 88)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Partie teilen").font(.headline).foregroundStyle(Color.ink)
                    Text("Als Video im Zeitraffer oder als Bild").font(.subheadline).foregroundStyle(Color.inkMuted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .outlined()
        }
        .buttonStyle(PressStyle())
        .task(id: record.id) {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            guard let film = GameFilm(record: record, showsStats: false, showsRemoteName: false), let exporter = try? await FilmExporter(film: film) else { return }
            let image = try? await exporter.still(at: film.reel.duration)
            withAnimation(.fade) { still = image }
        }
    }
}
