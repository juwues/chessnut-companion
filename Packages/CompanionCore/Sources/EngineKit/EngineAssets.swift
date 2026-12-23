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
        let pinned: (byteSize: Int, sha256: String) = switch model {
        case .small: (10_755_531, "ca22fc3031975932e693f9758149302efc177749165443ed52de828add8864fa")
        case .medium: (45_790_054, "c093e4c54ead1ca51a4a52135c0f21f64b8639a0469d128fea0d0cdeb6fac1c7")
        case .large: (156_141_484, "f0a383dbca0223dd9101bcc45a4094aaecfa45d535fc89b0064cdbbe30f06243")
        }
        return asset("maia3-\(model.rawValue).fp16.onnx", base: "https://huggingface.co/bqrio/maia3-onnx/resolve/923df9a2e9396b54a09b168bb858ebbd5e5b76bc/",
                     byteSize: pinned.byteSize, sha256: pinned.sha256)
    }

    private static func asset(_ name: String, base: String, byteSize: Int? = nil, sha256: String? = nil) -> EngineAsset {
        // Feste, gültige Zeichenketten; der Ersatzwert wird nie erreicht.
        EngineAsset(fileName: name, url: URL(string: base + name) ?? URL(fileURLWithPath: name),
                    byteSize: byteSize, sha256: sha256)
    }
}
