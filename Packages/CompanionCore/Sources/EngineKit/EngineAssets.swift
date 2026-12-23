import Foundation

public struct EngineAsset: Hashable, Sendable, Identifiable {
    public var fileName: String
    public var url: URL
    /// `nil`, solange noch nicht festgeschrieben.
    public var byteSize: Int?
    /// Hex, klein geschrieben; `nil`, solange noch nicht festgeschrieben.
    public var sha256: String?
    public var id: String { fileName }

    public init(fileName: String, url: URL, byteSize: Int? = nil, sha256: String? = nil) {
        self.fileName = fileName
        self.url = url
        self.byteSize = byteSize
        self.sha256 = sha256
    }
}

/// Dieselben Angaben stehen in `scripts/fetch-engines.sh`.
public enum EngineAssets {
    public static let stockfishNetwork = asset(
        "nn-f12a5c2e781c.nnue", base: "https://tests.stockfishchess.org/api/nn/",
        byteSize: 138_360_528, sha256: "f12a5c2e781cc2a11751a2773ecf4be9eb5e83b0c6512e03df6b971bda76c982")
    public static let maia5M = maiaAsset(.small)
    public static let maia23M = maiaAsset(.medium)
    public static let maia79M = maiaAsset(.large)

    public static let all = [stockfishNetwork, maia5M, maia23M, maia79M]

    public static func maia(_ model: MaiaModel) -> EngineAsset {
        switch model {
        case .small: maia5M
        case .medium: maia23M
        case .large: maia79M
        }
    }

    private static func maiaAsset(_ model: MaiaModel) -> EngineAsset {
        asset("maia3-\(model.rawValue).fp16.onnx", base: "https://huggingface.co/bqrio/maia3-onnx/resolve/main/")
    }

    private static func asset(_ name: String, base: String, byteSize: Int? = nil, sha256: String? = nil) -> EngineAsset {
        // Feste, gültige Zeichenketten; der Ersatzwert wird nie erreicht.
        EngineAsset(fileName: name, url: URL(string: base + name) ?? URL(fileURLWithPath: name),
                    byteSize: byteSize, sha256: sha256)
    }
}
