import PlaySession
import SwiftUI

/// Teilt eine beendete Partie als Video oder als Bild. Das Schlussbild steht da und lässt sich gleich teilen. Ist das Video fertig, kommt nur der Knopf zum Abspielen dazu.
struct ShareGameView: View {
    var record: GameRecord
    var pgn: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsStats: Bool
    @State private var showsName = false
    @State private var video: Video?
    @State private var progress = 0.0
    @State private var hasFailed = false

    private struct Video { var url: URL, still: Image }
    /// Das Schlussbild als eigenes Bild. Es ist sofort da und bleibt, falls das Video nicht gelingt.
    @State private var picture: (url: URL, preview: Image)?
    /// Was den Film ändert. Dann entsteht das Video neu.
    private struct Choice: Hashable { var stats: Bool, name: Bool, attempt: Int }
    @State private var attempt = 0

    init(record: GameRecord, pgn: String?) {
        self.record = record
        self.pgn = pgn
        _showsStats = State(initialValue: GameFilm.suggestsStats(for: record))
    }

    private var film: GameFilm? { GameFilm(record: record, showsStats: showsStats, showsRemoteName: showsName) }

    var body: some View {
        NavigationStack {
            // Alles auf einen Blick: Der Film nimmt den Platz, den der Rest lässt. Gerollt wird nur, wenn er dabei zu klein würde.
            ViewThatFits(in: .vertical) {
                VStack(spacing: 16) {
                    player.frame(minHeight: 280, idealHeight: 280)
                    options
                }
                .padding(.horizontal, 16)
                ScrollView {
                    VStack(spacing: 16) {
                        player
                        options
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screen()
            .safeAreaBar(edge: .bottom) { actions.padding(16).bottomBar() }
            .navigationTitle("Partie teilen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                if let pgn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu { PGNLink(pgn: pgn) } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Mehr").tint(Color.ink)
                    }
                }
            }
        }
        .task(id: Choice(stats: showsStats, name: showsName, attempt: attempt)) { await makeVideo() }
        .onDisappear(perform: tidyUp)
    }

    @ViewBuilder private var player: some View { if let film { FilmPlayer(film: film, isReady: video != nil) } }

    @ViewBuilder private var options: some View {
        let hasStats = GameFilm.stats(of: record) != nil, canName = GameFilm.canNameOpponent(record)
        if hasStats || canName {
            OptionList {
                if hasStats { ToggleRow(title: "Genauigkeit und Fehler", isOn: $showsStats) }
                if canName { ToggleRow(title: "Name des Gegners", isOn: $showsName) }
            }
        }
    }

    private var actions: some View {
        // Schon vor den ganz großen Schriften: Auf dem kleinsten iPhone bricht „Video entsteht“ sonst um.
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 12) {
            if hasFailed { Text(failure).font(.footnote).foregroundStyle(Color.inkMuted).multilineTextAlignment(.center) }
            layout {
                shareVideo.buttonStyle(.primary)
                sharePicture.buttonStyle(.secondary)
            }
        }
    }

    private var failure: String {
        picture == nil ? "Video und Bild sind nicht gelungen." : "Das Video ist nicht gelungen. Das Bild kannst du teilen."
    }

    @ViewBuilder private var shareVideo: some View {
        if hasFailed {
            Button { attempt += 1 } label: { videoLabel("Noch einmal") }.accessibilityLabel("Video noch einmal erstellen")
        } else {
            // Beim Warten schon derselbe Knopf, sonst ginge die Füllung nicht in die fertige Hauptaktion über. Die Adresse ist bis dahin nur ein Platzhalter.
            ShareLink(item: video?.url ?? .temporaryDirectory, preview: SharePreview(film?.title ?? "", image: video?.still ?? Image(systemName: "film"))) {
                videoLabel(video == nil ? nil : "Video teilen")
            }
            .waiting(video == nil, progress: progress)
        }
    }

    /// Ohne Text, wie weit das Video ist. Der Platz dafür bleibt danach frei, sonst schrumpfte der Knopf und der Film rückte nach.
    private func videoLabel(_ text: String? = nil) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Text("Video entsteht")
                Text("\(Int(progress * 100)) %").font(.footnote).monospacedDigit()
            }
            .opacity(text == nil ? 1 : 0)
            .accessibilityHidden(text != nil)
            if let text { Text(text) }
        }
    }

    private var sharePicture: some View {
        ShareLink(item: picture?.url ?? .temporaryDirectory, preview: SharePreview(film?.title ?? "", image: picture?.preview ?? Image(systemName: "photo"))) { Text("Bild teilen") }
            .disabled(picture == nil)
            // Nach dem Umschalten ist das neue Bild gleich da. Der Knopf wird erst blass, wenn es doch dauert, sonst flackerte er jedes Mal.
            .animation(picture == nil ? .fade.delay(0.5) : .fade, value: picture == nil)
    }

    private func tidyUp() {
        for url in [video?.url, picture?.url].compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
    }

    private func makeVideo() async {
        tidyUp()
        (video, picture, progress, hasFailed) = (nil, nil, 0, false)
        guard let film else { return }
        do {
            let exporter = try await FilmExporter(film: film)
            let name = "Schachpartie-\(UUID().uuidString.prefix(6))"
            let final = UIImage(cgImage: try await exporter.still(at: film.reel.duration))
            // Wurde inzwischen umgeschaltet, darf dieses Bild das neue nicht ersetzen. Ebenso unten beim Video.
            try Task.checkCancellation()
            if let data = final.jpegData(compressionQuality: 0.92) {
                let url = URL.temporaryDirectory.appending(path: "\(name).jpg")
                try data.write(to: url)
                picture = (url, Image(uiImage: final))
            }
            let url = URL.temporaryDirectory.appending(path: "\(name).mp4")
            let still = try await exporter.still(at: 0)
            let started = ContinuousClock.now
            try await exporter.write(to: url) { if !Task.isCancelled { progress = $0 } }
            #if DEBUG
            let took = ContinuousClock.now - started, cost = exporter.cost
            print("Film: \(film.reel.duration) s lang, \((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) Byte, entstanden in \(took): 3D \(cost.scene), Text \(cost.text), Rest und Kodieren \(took - cost.scene - cost.text), \(url.path)")
            fflush(stdout)
            #endif
            guard !Task.isCancelled else { return try FileManager.default.removeItem(at: url) }
            video = Video(url: url, still: Image(decorative: still, scale: 3))
            AccessibilityNotification.Announcement("Video ist fertig").post()
        } catch {
            guard !Task.isCancelled else { return }
            hasFailed = true
            AccessibilityNotification.Announcement(failure).post()
        }
    }
}

/// Die Züge als Text. Wer das braucht, kennt das Kürzel, alle anderen lesen, wofür es gut ist. Steht deshalb immer unter „Mehr“.
struct PGNLink: View {
    var pgn: String

    var body: some View {
        ShareLink(item: pgn) {
            Text("Als PGN teilen")
            Text("Für andere Schach-Apps")
            Image(systemName: "doc.text")
        }
    }
}

/// Das übliche Zeichen zum Teilen in der Kopfleiste, links neben „Mehr“. Es fehlt, solange es nichts zu zeigen gibt.
struct ShareToolbarItem: ToolbarContent {
    var record: GameRecord
    @Binding var isSharing: Bool

    var body: some ToolbarContent {
        if GameFilm.exists(for: record) {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Teilen", systemImage: "square.and.arrow.up") { isSharing = true }.tint(Color.ink)
            }
        }
    }
}

extension View {
    func shareSheet(for record: GameRecord, isPresented: Binding<Bool>) -> some View { modifier(ShareSheet(record: record, isPresented: isPresented)) }
}

private struct ShareSheet: ViewModifier {
    var record: GameRecord
    @Binding var isPresented: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) { ShareGameView(record: record, pgn: try? record.pgn(playerName: model.lichess.name ?? "Ich")) }
    }
}
