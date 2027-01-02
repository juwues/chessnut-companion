import BoardLink
import ChessDomain
import PlaySession
import SwiftUI

/// Prüft ein Brett, das noch Beta ist: Figuren, LEDs und Ton, am Ende ein Bericht, den man teilen kann.
struct BoardCheckView: View {
    let check: BoardCheck
    /// Als Seite im Fenster zum Verbinden führt schon der Pfeil hinaus.
    var isPage = false
    /// Schließt das ganze Fenster.
    var close: () -> Void

    @Environment(AppModel.self) private var model
    /// Die nächste Frage hat ihre Knöpfe an derselben Stelle. Ein doppelter Tipp soll sie nicht gleich mit beantworten.
    @State private var acceptsAnswer = false

    private var isConnected: Bool { model.hub.state.isConnected }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                picture
                VStack(alignment: .leading, spacing: 24) {
                    WindowMessage(title, text)
                    if check.current == nil { results } else if isConnected, check.current == .tone {
                        Button("Noch einmal abspielen") { check.repeatTone() }.buttonStyle(.compact)
                    }
                }
                .id(check.current)
                .transition(.swap)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .screen()
        .safeAreaBar(edge: .bottom, spacing: 0) { action }
        .navigationTitle("Brett prüfen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isPage { ToolbarItem(placement: .cancellationAction) { CloseButton { close() } } }
        }
        .animation(.page, value: check.current)
        .animation(.page, value: isConnected)
        .onAppear { check.start() }
        .onDisappear { check.stop() }
        .task(id: check.current) {
            acceptsAnswer = false
            try? await Task.sleep(for: .milliseconds(500))
            acceptsAnswer = !Task.isCancelled
        }
        .onChange(of: check.current) { AccessibilityNotification.Announcement(title).post() }
        .sensoryFeedback(.success, trigger: check.results[.pieces]) { _, fits in fits == true }
    }

    /// Zeigt, was die App vom Brett weiß: die Figuren darauf und die Felder, die leuchten sollen.
    private var picture: some View {
        TableBoard(placement: (isConnected ? model.hub.livePlacement : nil) ?? .empty, lit: check.current == .leds ? BoardCheck.litSquares : [])
            // Am Ende zählt das Ergebnis, es soll ohne Rollen zu sehen sein.
            .frame(width: check.current == nil ? 190 : 290)
            .saturation(isConnected ? 1 : 0)
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel(check.current == .leds ? "Auf dem Bild leuchten e2 und e4" : "Das Brett, wie die App es sieht")
    }

    private var title: String {
        guard isConnected || check.current == nil else { return "Das Brett ist nicht mehr verbunden" }
        return switch check.current {
        case .pieces: "Stell die Figuren in die Grundstellung"
        case .leds: "Leuchten am Brett dieselben zwei Felder?"
        case .tone: "Hast du einen Ton gehört?"
        case nil: check.failed.isEmpty ? "Alles passt" : "Noch passt nicht alles"
        }
    }

    private var text: String {
        guard isConnected || check.current == nil else { return "Schalte es ein und leg dein Gerät daneben, dann geht es hier weiter." }
        return switch check.current {
        case .pieces: "Das Bild zeigt, was die App auf deinem Brett erkennt. Stimmt alles, geht es von selbst weiter."
        case .leds: "Das Feld vor dem weißen König und das zwei weiter vorn. Alle anderen sollten dunkel sein."
        case .tone: "Er kommt kurz aus dem Brett, nicht aus deinem Gerät."
        case nil where check.failed.isEmpty: "Du kannst auf dem Brett spielen."
        case nil where check.failed.contains(.pieces): "Spiel solange in der App. Der Bericht hilft, den Fehler zu finden."
        case nil where check.failed.contains(.leds): "Spielen kannst du trotzdem, den Zug des Gegners siehst du auf dem Bildschirm. Der Bericht hilft, den Fehler zu finden."
        case nil: "Spielen kannst du trotzdem. Der Bericht hilft, den Fehler zu finden."
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 16) {
            OptionList {
                ForEach(check.parts, id: \.self) { part in
                    let fits = check.results[part] == true
                    HStack {
                        Text(part.title).foregroundStyle(Color.ink)
                        Spacer(minLength: 12)
                        Label(fits ? "Passt" : "Passt nicht", systemImage: fits ? "checkmark" : "xmark")
                            .foregroundStyle(fits ? Color.good : Color.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if check.failed.isEmpty { share.buttonStyle(.compact) }
                Text("Im Bericht stehen nur das Brett, diese Ergebnisse und die Versionen von App und iOS.")
                    .font(.subheadline).foregroundStyle(Color.inkMuted)
            }
        }
    }

    private var share: some View { ShareLink(item: check.report(system: Self.system)) { Text("Bericht teilen") } }

    @MainActor private static var system: String {
        "App \(Bundle.main.version?.description ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")), iOS \(UIDevice.current.systemVersion)"
    }

    @ViewBuilder private var action: some View {
        switch check.current {
        case nil where check.failed.isEmpty: Button("Fertig") { close() }.windowAction()
        case nil:
            answers {
                share.buttonStyle(.primary)
                Button("Fertig") { close() }.buttonStyle(.secondary)
            }
        case _ where !isConnected: EmptyView()
        case .pieces: answers { Button("Das Bild stimmt nicht") { check.answer(false) }.buttonStyle(.secondary) }
        case .leds, .tone:
            answers {
                Button("Ja") { check.answer(true) }.buttonStyle(.primary)
                Button("Nein") { check.answer(false) }.buttonStyle(.secondary)
            }
        }
    }

    private func answers(@ViewBuilder _ buttons: () -> some View) -> some View {
        VStack(spacing: 8) { buttons() }
            .allowsHitTesting(acceptsAnswer)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .bottomBar()
    }
}

private extension BoardCheck.Part {
    var title: String {
        switch self {
        case .pieces: "Figuren"
        case .leds: "LEDs"
        case .tone: "Ton"
        }
    }
}
