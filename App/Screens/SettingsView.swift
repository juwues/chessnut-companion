import Coach
import EngineKit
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
                    BoardStatusRow()
                    if model.hub.state.isConnected {
                        Button("Trennen") {
                            settings.remembersBoard = false
                            model.hub.disconnect()
                        }
                        .buttonStyle(.compact)
                    }
                    Toggle("Zielfelder leuchten lassen", isOn: $settings.showsLegalTargets)
                        .onChange(of: settings.showsLegalTargets) { _, new in model.hub.showsLegalTargets = new }
                } header: { header("Brett") } footer: {
                    Text("Hebst du eine Figur an, zeigen die LEDs, wohin sie darf.").foregroundStyle(Color.inkMuted)
                }

                Section { ForEach(MaiaModel.allCases, id: \.self, content: modelRow) } header: { header("Maia-Modelle") }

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

                Section {
                    Toggle("Live-Coach", isOn: $settings.liveCoach)
                    if model.hasClaudeKey {
                        Picker("Modell", selection: $settings.claudeModel) {
                            ForEach(ClaudeModel.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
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
                } header: { header("Coach") } footer: {
                    Text("Der Live-Coach meldet sich, wenn du einen schwachen Zug gespielt hast. Viele Hinweise entstehen direkt auf dem Gerät. Mit einem Claude-Schlüssel erklärt Claude kniffligere Stellungen, bespricht ganze Partien und beantwortet Fragen. Der Schlüssel bleibt in der Keychain dieses Geräts, Anfragen rechnet Anthropic über dein Konto ab. Übertragen werden nur Züge und Bewertungen.").foregroundStyle(Color.inkMuted)
                }

                Section {
                    Picker("Darstellung", selection: $settings.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    NavigationLink("Lizenzen") { LicensesView() }
                }
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(Color.ink).textCase(nil)
    }

    private func modelRow(_ item: MaiaModel) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(item.detail).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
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
