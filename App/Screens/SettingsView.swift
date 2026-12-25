import Coach
import EngineKit
import PlaySession
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var keyFailed = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Group {
                Section {
                    BoardStatusRow().fullSeparator()
                    if model.hub.state.isConnected {
                        Button("Trennen") {
                            settings.remembersBoard = false
                            model.hub.disconnect()
                        }
                        .buttonStyle(.compact)
                        .fullSeparator()
                    }
                    Toggle("Zielfelder leuchten lassen", isOn: $settings.showsLegalTargets)
                        .onChange(of: settings.showsLegalTargets, model.applyBoardOptions)
                    Toggle("Gegnerzug blinken lassen", isOn: $settings.blinksOpponentMove)
                        .onChange(of: settings.blinksOpponentMove, model.applyBoardOptions)
                    Toggle("Töne am Brett", isOn: $settings.playsBoardTones)
                        .onChange(of: settings.playsBoardTones, model.applyBoardOptions)
                    if model.hub.state.isConnected { BoardTestButton().buttonStyle(.compact).fullSeparator() }
                } header: { header("Brett") } footer: {
                    Text("Zielfelder leuchten, sobald du eine Figur anhebst. Töne kommen beim Gegnerzug und wenn eine Figur falsch steht.").foregroundStyle(Color.inkMuted)
                }

                Section {
                    Picker("Bedenkzeit des Gegners", selection: $settings.opponentPace) {
                        ForEach(OpponentPace.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } header: { header("Partie") } footer: {
                    Text("Natürlich heißt: mal schneller, mal langsamer, je nach Stellung.").foregroundStyle(Color.inkMuted)
                }

                Section { ForEach(MaiaModel.allCases, id: \.self) { ModelRow(item: $0) } } header: { header("Maia-Modelle") }

                Section {
                    if let name = settings.lichessName {
                        LabeledContent("Angemeldet als", value: name)
                        Toggle("Partien dort speichern", isOn: $settings.uploadsToLichess)
                        Button("Abmelden") { model.signOutOfLichess() }.buttonStyle(.compact)
                    } else {
                        Button(model.isSigningIn ? "Anmeldung läuft" : "Bei Lichess anmelden") { model.signInToLichess() }
                            .buttonStyle(.compact)
                            .disabled(model.isSigningIn)
                    }
                    if let problem = model.lichessProblem { Text(problem).foregroundStyle(Color.inkMuted) }
                } header: { header("Lichess") } footer: {
                    Text("Beendete Partien landen als importierte Partien in deinem Konto.").foregroundStyle(Color.inkMuted)
                }

                Section { Toggle("Live-Coach", isOn: $settings.liveCoach) } header: { header("Coach") } footer: {
                    Text("Meldet sich kurz, wenn ein Zug schwach war. Du kannst ihn dann zurücknehmen oder einfach weiterspielen. Für Partien zu zweit schaltest du ihn beim Start der Partie ein.").foregroundStyle(Color.inkMuted)
                }

                Section {
                    if model.hasClaudeKey {
                        Picker("Claude im Coach", selection: $settings.claudeModel) {
                            ForEach(ClaudeModel.allCases, id: \.self) { item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                                }
                                .tag(item)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        Button("Schlüssel entfernen", role: .destructive) { keyFailed = !model.setClaudeKey("") }
                            .buttonStyle(.compact)
                    } else {
                        SecureField("Claude-API-Schlüssel", text: $key, prompt: Text("Claude-API-Schlüssel").foregroundStyle(Color.inkMuted))
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button("Speichern") {
                            keyFailed = !model.setClaudeKey(key)
                            key = ""
                        }
                        .buttonStyle(.compact)
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if keyFailed { Text("Der Schlüssel ließ sich nicht sichern.").foregroundStyle(Color.inkMuted) }
                } footer: {
                    Text("Mit einem Schlüssel erklärt Claude kniffligere Stellungen, bespricht ganze Partien und beantwortet Fragen. Der Schlüssel bleibt in der Keychain dieses Geräts, Anfragen rechnet Anthropic über dein Konto ab. Übertragen werden nur Züge, Bewertungen und deine Fragen.").foregroundStyle(Color.inkMuted)
                }

                Section {
                    Picker("Darstellung", selection: $settings.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Button("Einführung ansehen") { model.isShowingIntro = true }.buttonStyle(.compact)
                    NavigationLink("Lizenzen") { LicensesView() }
                }
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.large)
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(Color.ink).textCase(nil)
    }
}

/// Lässt das Brett einmal durchleuchten, damit man LEDs und Ton prüfen kann.
struct BoardTestButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.hub.isTesting ? "Test läuft" : "LEDs und Ton testen") { model.hub.runSelfTest() }
            .disabled(model.hub.isTesting)
    }
}

/// Ein Maia-Modell mit Laden, Fortschritt und Löschen.
struct ModelRow: View {
    var item: MaiaModel
    var showsSize = false

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
                if showsSize { Text(item.sizeText).font(.subheadline).foregroundStyle(Color.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            switch model.library.state(item) {
            case .ready where item == .small: EmptyView()
            case .ready: Button("Löschen") { model.library.delete(item) }
            case .loading(let progress):
                Button("\(Int(progress * 100)) %") { model.library.cancel(item) }.monospacedDigit().accessibilityHint("Bricht den Download ab")
            case .missing: Button("Laden") { model.library.download(item) }
            case .failed: Button("Erneut laden") { model.library.download(item) }
            }
        }
        .buttonStyle(.compact)
    }
}

struct LicensesView: View {
    private static let items: [(name: String, license: String, url: String)] = [
        ("Stockfish", "GPL-3.0", "https://github.com/official-stockfish/Stockfish"),
        ("StockfishEmbedded", "GPL-3.0", "https://github.com/Trickfest/StockfishEmbedded"),
        ("Maia-3", "AGPL-3.0", "https://github.com/CSSLab/maia3"),
        ("MaiaEmbedded", "AGPL-3.0", "https://github.com/Trickfest/MaiaEmbedded"),
        ("ONNX Runtime", "MIT", "https://github.com/microsoft/onnxruntime"),
        ("ChessKit", "MIT", "https://github.com/chesskit-app/chesskit-swift"),
        ("EasyLinkSwiftSDK", "MIT", "https://github.com/NSStudent/EasyLinkSwiftSDK"),
        ("chessnut-rust", "GPL-3.0", "https://crates.io/crates/chessnut-rust"),
        ("Figuren von Colin M. L. Burnett", "GPL-2.0+", "https://github.com/lichess-org/lila"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.items, id: \.name) { item in
                    if let url = URL(string: item.url) {
                        Link(destination: url) { LabeledContent(item.name, value: item.license) }
                    }
                }
            } footer: {
                Text("Diese App ist freie Software unter der GPL-3.0. Quelltext: github.com/juwues/chessnut-companion").foregroundStyle(Color.inkMuted)
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Lizenzen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    /// Knöpfe haben Innenabstand, ohne das begänne die Trennlinie erst an ihrer Beschriftung.
    func fullSeparator() -> some View { alignmentGuide(.listRowSeparatorLeading) { _ in 0 } }
}
