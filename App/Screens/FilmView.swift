import PlaySession
import SwiftUI

/// Zeigt den Film der Partie und teilt ihn als Video. Das Video entsteht nebenher, während man zusieht.
struct FilmView: View {
    var record: GameRecord
    var pgn: String?

    @Environment(\.dismiss) private var dismiss
    @State private var showsStats: Bool
    @State private var showsName = false
    @State private var video: Video?
    @State private var progress = 0.0
    @State private var hasFailed = false

    private struct Video { var url: URL, still: Image }
    /// Was den Film ändert. Dann entsteht das Video neu.
    private struct Choice: Hashable { var stats: Bool, name: Bool }

    init(record: GameRecord, pgn: String?) {
        self.record = record
        self.pgn = pgn
        _showsStats = State(initialValue: GameFilm.suggestsStats(for: record))
    }

    private var film: GameFilm? { GameFilm(record: record, showsStats: showsStats, showsRemoteName: showsName) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let film { FilmPlayer(film: film) }
                    if GameFilm.stats(of: record) != nil || record.remoteName != nil {
                        OptionList {
                            if GameFilm.stats(of: record) != nil { ToggleRow(title: "Genauigkeit und Fehler", isOn: $showsStats) }
                            if record.remoteName != nil { ToggleRow(title: "Name des Gegners", isOn: $showsName) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .screen()
            .safeAreaBar(edge: .bottom) { actions.padding(16).bottomBar() }
            .navigationTitle("Partie als Film")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .task(id: Choice(stats: showsStats, name: showsName)) { await makeVideo() }
        .onDisappear { if let video { try? FileManager.default.removeItem(at: video.url) } }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let video {
                ShareLink(item: video.url, preview: SharePreview(film?.title ?? "", image: video.still)) { Text("Video teilen") }.buttonStyle(.primary)
            } else if hasFailed {
                Button("Noch einmal versuchen") { Task { await makeVideo() } }.buttonStyle(.primary)
            } else {
                Button("Video entsteht, \(Int(progress * 100)) %") {}.buttonStyle(.primary).disabled(true).monospacedDigit()
            }
            if let pgn { ShareLink(item: pgn) { Text("Als PGN teilen") }.buttonStyle(.quiet) }
        }
    }

    private func makeVideo() async {
        if let video { try? FileManager.default.removeItem(at: video.url) }
        (video, progress, hasFailed) = (nil, 0, false)
        guard let film else { return }
        do {
            let exporter = try await FilmExporter(film: film)
            let url = URL.temporaryDirectory.appending(path: "Schachpartie-\(UUID().uuidString.prefix(6)).mp4")
            let still = try await exporter.still(at: 0)
            let started = ContinuousClock.now
            try await exporter.write(to: url) { progress = $0 }
            #if DEBUG
            let took = ContinuousClock.now - started, cost = exporter.cost
            print("Film: \(film.reel.duration) s lang, \((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) Byte, entstanden in \(took): 3D \(cost.scene), Text \(cost.text), Rest und Kodieren \(took - cost.scene - cost.text), \(url.path)")
            fflush(stdout)
            #endif
            video = Video(url: url, still: Image(decorative: still, scale: 3))
        } catch is CancellationError {
        } catch {
            hasFailed = true
        }
    }
}
