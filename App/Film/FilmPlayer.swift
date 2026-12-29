import PlaySession
import SwiftUI

/// Spielt einen Film direkt in der App, in einer Schleife. Braucht kein Video und eignet sich damit für jede Stelle, die eine Partie in Bewegung zeigt.
struct FilmPlayer: View {
    var film: GameFilm

    @State private var scene: TableScene?
    @State private var start = Date.now
    @State private var stoppedAt: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: stoppedAt != nil || scene == nil)) { timeline in
            let time = stoppedAt ?? (scene == nil ? 0 : timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: film.reel.duration))
            ZStack {
                Rectangle().fill(.felt)
                if let scene {
                    FilmCanvas(scene: scene, frame: film.reel.frame(at: time))
                }
                GeometryReader { proxy in
                    FilmCard(film: film, moment: .init(film: film, time: time))
                        .scaleEffect(proxy.size.width / FilmCard.size.width, anchor: .topLeading)
                }
            }
        }
        .aspectRatio(FilmCard.size, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .overlay {
            if stoppedAt != nil {
                Image(systemName: "play.fill").font(.title).foregroundStyle(.white).padding(20).background(.black.opacity(0.45), in: .circle).allowsHitTesting(false)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Film der Partie. \(film.players). \(film.title). \(film.detail). \(film.note ?? "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(stoppedAt == nil ? "Hält an" : "Spielt ab")
        .task {
            if reduceMotion { stoppedAt = 0 }
            guard let shapes = try? await TableScene.Shapes.load() else { return }
            scene = try? TableScene(bottom: film.reel.bottom, aspect: FilmCard.size.width / FilmCard.size.height, shapes: shapes, headline: film.headline)
            start = .now
        }
    }

    private func toggle() {
        if let time = stoppedAt {
            start = .now - time
            stoppedAt = nil
        } else {
            stoppedAt = Date.now.timeIntervalSince(start).truncatingRemainder(dividingBy: film.reel.duration)
        }
    }
}
