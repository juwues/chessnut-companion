import PlaySession
import SwiftUI

/// Lizenzen mit vollem Wortlaut. GPL, AGPL, MIT und OFL verlangen, dass er der App beiliegt, ein Link genügt nicht.
struct LicensesView: View {
    private static let parts: [LicensedPart] = [
        LicensedPart(name: "Stockfish", license: "GPL-3.0", source: "https://github.com/official-stockfish/Stockfish", text: "GPL-3.0"),
        LicensedPart(name: "StockfishEmbedded", license: "GPL-3.0", source: "https://github.com/Trickfest/StockfishEmbedded", text: "GPL-3.0"),
        LicensedPart(name: "Maia-3", license: "AGPL-3.0", source: "https://github.com/CSSLab/maia3", text: "AGPL-3.0"),
        LicensedPart(name: "MaiaEmbedded", license: "AGPL-3.0", source: "https://github.com/Trickfest/MaiaEmbedded", text: "AGPL-3.0"),
        LicensedPart(name: "ONNX Runtime", license: "MIT", source: "https://github.com/microsoft/onnxruntime", text: "ONNXRuntime"),
        LicensedPart(name: "Bestandteile von ONNX Runtime", license: "Verschiedene", source: "https://github.com/microsoft/onnxruntime/blob/v1.24.2/ThirdPartyNotices.txt",
                     text: "ONNXRuntime-ThirdPartyNotices"),
        LicensedPart(name: "ChessKit", license: "MIT", source: "https://github.com/chesskit-app/chesskit-swift", text: "ChessKit"),
        LicensedPart(name: "EasyLinkSDK", license: "MIT", source: "https://github.com/chessnutech/EasyLinkSDK", text: "EasyLinkSDK"),
        LicensedPart(name: "EasyLinkSwiftSDK", license: "MIT", source: "https://github.com/NSStudent/EasyLinkSwiftSDK", text: "EasyLinkSwiftSDK"),
        LicensedPart(name: "chessnut-rust", license: "GPL-3.0", source: "https://github.com/vivanotica/chessnut-rust", text: "GPL-3.0"),
        LicensedPart(name: "Instrumente FluidR3", license: "MIT", source: "https://packages.debian.org/source/stable/fluid-soundfont", text: "FluidR3"),
        LicensedPart(name: "Schrift Bodoni Moda", license: "OFL-1.1", source: "https://fonts.google.com/specimen/Bodoni+Moda", text: "OFL-BodoniModa"),
        // „Oder später“ erlaubt die Fassung 3, unter der auch die App steht.
        LicensedPart(name: "Figuren von Colin M. L. Burnett", license: "GPL-2.0+", source: "https://github.com/lichess-org/lila", text: "GPL-3.0"),
    ]

    private static let ownCode = LicensedPart(
        name: "Diese App", license: "GPL-3.0", source: "https://github.com/juwues/chessnut-companion/tree/\(Bundle.main.text("SourceRevision") ?? "main")", text: "GPL-3.0"
    )

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: "\(Bundle.main.text("CFBundleShortVersionString") ?? "") (\(Bundle.main.text("CFBundleVersion") ?? ""))")
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.surface)
                row(Self.ownCode)
            } footer: {
                SettingsNote("Diese App ist freie Software. Du darfst sie weitergeben und verändern, solange die Lizenz dieselbe bleibt.")
            }
            Section {
                ForEach(Self.parts) { row($0) }
            } header: { SettingsHeader("Verwendete Software") }
            Section {
                SettingsNote("Namen und Logos von Lichess und Chess.com gehören den Plattformen. In der App zeigen sie nur, welche Plattform gemeint ist. Das Bluetooth-Zeichen ist eine Marke der Bluetooth SIG, Inc. und zeigt, worüber sich dein Brett verbindet. Nichts davon fällt unter die Lizenz dieser App.")
                    .font(.subheadline)
                    .listRowBackground(Color.surface)
            } header: { SettingsHeader("Marken") }
        }
        .scrollContentBackground(.hidden)
        .screen()
        .navigationTitle("Lizenzen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ part: LicensedPart) -> some View {
        NavigationLink { LicenseTextView(part: part) } label: { LabeledContent(part.name, value: part.license) }
            .listRowBackground(Color.surface)
    }
}

private struct LicensedPart: Identifiable {
    var name: String
    var license: String
    var source: String
    /// Name der Datei unter `App/Licenses`.
    var text: String

    var id: String { name }

    /// Die Vorlagen sind für 80 Zeichen je Zeile umbrochen und eingerückt, auf dem iPhone bricht das doppelt um. Der Wortlaut bleibt gleich.
    var paragraphs: [String] {
        guard let url = Bundle.main.url(forResource: text, withExtension: "txt"), let content = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return content.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .split(separator: "")
            .map { $0.joined(separator: " ") }
    }
}

private struct LicenseTextView: View {
    var part: LicensedPart

    @State private var paragraphs: [String] = []

    var body: some View {
        ScrollView {
            // Die Hinweise zu ONNX Runtime haben über tausend Absätze.
            LazyVStack(alignment: .leading, spacing: 12) {
                if let url = URL(string: part.source) {
                    Link("Quelltext ansehen", destination: url).buttonStyle(.compact).padding(.bottom, 4)
                }
                ForEach(paragraphs.indices, id: \.self) { Text(paragraphs[$0]).font(.footnote).textSelection(.enabled) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .screen()
        .navigationTitle(part.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { paragraphs = part.paragraphs }
    }
}

extension Bundle {
    fileprivate func text(_ key: String) -> String? { (object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 } }
    var version: AppVersion? { text("CFBundleShortVersionString").flatMap(AppVersion.init) }
}
