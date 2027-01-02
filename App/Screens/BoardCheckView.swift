import BoardLink
import ChessDomain
import PlaySession
import SwiftUI

/// Prüft ein Brett, das noch Beta ist: Figuren, LEDs und Ton, am Ende ein Bericht, den man teilen kann.
struct BoardCheckView: View {
    let check: BoardCheck
    /// Schließt das ganze Fenster, auch wenn die Prüfung darin nur eine Seite ist.
    var close: () -> Void

    @Environment(AppModel.self) private var model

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
        .toolbar { ToolbarItem(placement: .confirmationAction) { CloseButton { close() } } }
        .animation(.page, value: check.current)
        .animation(.page, value: isConnected)
        .onAppear { check.start() }
        .onDisappear { check.stop() }
        .onChange(of: check.current) { AccessibilityNotification.Announcement(title).post() }
        .sensoryFeedback(.success, trigger: check.results[.pieces]) { _, fits in fits == true }
    }

    /// Zeigt, was die App vom Brett weiß: die Figuren darauf und die Felder, die leuchten sollen.
    private var picture: some View {
        TableBoard(placement: (isConnected ? model.hub.livePlacement : nil) ?? .empty, lit: check.current == .leds ? BoardCheck.litSquares : [])
            .frame(width: 290)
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
        case .leds: "Das Feld vor dem weißen König und das übernächste, sonst keins."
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
                ShareLink(item: check.report(system: Self.system)) { Text("Bericht teilen") }.buttonStyle(.compact)
                Text("Darin stehen nur das Brett, diese Ergebnisse und die Versionen von App und iOS.")
                    .font(.subheadline).foregroundStyle(Color.inkMuted)
            }
        }
    }

    @MainActor private static var system: String {
        "App \(Bundle.main.version?.description ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")), iOS \(UIDevice.current.systemVersion)"
    }

    @ViewBuilder private var action: some View {
        switch check.current {
        case nil: Button("Fertig") { close() }.windowAction()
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
