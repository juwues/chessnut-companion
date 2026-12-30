import PlaySession
import SwiftUI

/// Spielt einen Film direkt in der App, in einer Schleife. Braucht kein Video und eignet sich damit für jede Stelle, die eine Partie in Bewegung zeigt.
struct FilmPlayer: View {
    var film: GameFilm
    /// Solange zeigt er still das Schlussbild, danach beginnt der Film von vorn. Die Grafik gehört so lange dem Video.
    var isWaiting = false

    @State private var scene: TableScene?
    @State private var start = Date.now
    @State private var stoppedAt: Double?
    /// Wer selbst anhält, bleibt stehen, auch wenn das Video fertig wird.
    @State private var isPaused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: stoppedAt != nil || scene == nil)) { timeline in
            let time = stoppedAt ?? (scene == nil ? 0 : timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: film.reel.duration))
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
        .onTapGesture(perform: toggle)
        .overlay {
            // Beim Warten verdeckte das Zeichen nur das Schlussbild.
            if stoppedAt != nil, !isWaiting || isPaused {
                Image(systemName: "play.fill").font(.title).foregroundStyle(.white).padding(20).background(.black.opacity(0.45), in: .circle).allowsHitTesting(false)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Film der Partie. \(film.title). \(film.detail). \(film.facts.map { "\($0.label) \($0.value)" }.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(stoppedAt == nil ? "Hält an" : "Spielt ab")
        // Mit und ohne Eckdaten ist die Fläche verschieden hoch, sie gehört zur Szene. Bis die neue steht, bleibt die alte zu sehen.
        .task(id: FilmCard.panel(for: film)) {
            let isFirst = scene == nil
            guard let shapes = try? await TableScene.Shapes.load(), !Task.isCancelled else { return }
            scene = TableScene(reel: film.reel, aspect: FilmCard.size.width / FilmCard.size.height, shapes: shapes, panel: FilmCard.panel(for: film))
            if isFirst { start = .now }
        }
        // Was man an- oder ausschaltet, steht nur im Schlussbild. Also gleich dorthin, noch bevor das neue Video beginnt.
        .onChange(of: [film.detail] + film.facts.map(\.label)) {
            if stoppedAt != nil { stoppedAt = film.reel.still } else { start = .now - film.reel.still }
        }
        .onChange(of: isWaiting, initial: true) {
            if isWaiting {
                stoppedAt = film.reel.still
            } else if reduceMotion {
                stoppedAt = stoppedAt ?? film.reel.still
            } else if stoppedAt != nil, !isPaused {
                start = .now
                stoppedAt = nil
            }
        }
    }

    private func toggle() {
        if let time = stoppedAt {
            // Vom Schlussbild aus geht es von vorn los, dort bewegt sich nichts mehr.
            start = .now - (time < film.reel.still ? time : 0)
            stoppedAt = nil
            isPaused = false
        } else {
            isPaused = true
            stoppedAt = Date.now.timeIntervalSince(start).truncatingRemainder(dividingBy: film.reel.duration)
        }
    }
}
