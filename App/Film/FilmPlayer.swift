import PlaySession
import SwiftUI

/// Zeigt das Schlussbild einer Partie und spielt auf Antippen den Film dazu, einmal bis zum Ende. Von selbst bewegt sich nichts.
/// Braucht dafür kein Video und eignet sich damit für jede Stelle, die eine Partie in Bewegung zeigt.
struct FilmPlayer: View {
    var film: GameFilm
    /// Erst dann gibt es den Knopf zum Abspielen. Vorher gehört die Grafik dem Video, das gerade entsteht.
    var isReady = true

    @State private var scene: TableScene?
    @State private var playback = FilmPlayback()

    var body: some View {
        TimelineView(.animation(paused: !playback.isRunning)) { timeline in
            let time = playback.time(in: film.reel, at: timeline.date)
            ZStack {
                Image(.introFilm).resizable()
                if let scene {
                    FilmCanvas(scene: scene, frame: film.reel.frame(at: time)).id(ObjectIdentifier(scene))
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
        .onTapGesture { if isReady { playback.toggle(in: film.reel, at: .now) } }
        .overlay {
            ZStack {
                if isReady, !playback.isRunning {
                    Image(systemName: "play.fill").font(.title).foregroundStyle(.white).padding(20).background(.black.opacity(0.45), in: .circle).allowsHitTesting(false)
                }
            }
            .animation(.fade, value: isReady && !playback.isRunning)
        }
        .accessibilityElement()
        .accessibilityLabel("Film der Partie. \(film.title). \(film.detail). \(film.facts.map { "\($0.label) \($0.value)" }.joined(separator: ", "))")
        .accessibilityAddTraits(isReady ? .isButton : .isImage)
        .accessibilityHint(isReady ? playback.isRunning ? "Hält an" : "Spielt ab" : "")
        // Mit und ohne Eckdaten ist die Fläche verschieden hoch, sie gehört zur Szene. Bis die neue steht, bleibt die alte zu sehen.
        .task(id: FilmCard.panel(for: film)) {
            guard let shapes = try? await TableScene.Shapes.load(), !Task.isCancelled else { return }
            scene = TableScene(reel: film.reel, aspect: FilmCard.size.width / FilmCard.size.height, shapes: shapes, panel: FilmCard.panel(for: film))
        }
        // Nach dem letzten Bild kommt der Knopf zum Abspielen wieder.
        .task(id: playback) {
            guard playback.isRunning else { return }
            let rest = film.reel.duration - playback.time(in: film.reel, at: .now)
            guard (try? await Task.sleep(for: .seconds(rest))) != nil else { return }
            playback.rest()
        }
        // Was man an- oder ausschaltet, steht nur im Schlussbild. Also gleich dorthin zurück.
        .onChange(of: [film.detail] + film.facts.map(\.label)) { playback.rest() }
        .onChange(of: isReady) { if !isReady { playback.rest() } }
    }
}
