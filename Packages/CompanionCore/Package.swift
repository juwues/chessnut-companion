// swift-tools-version: 6.2
import PackageDescription

// Plattformneutraler Kern der App. Alles hier läuft auch unter Linux,
// damit die Tests ohne Simulator in Sekunden durchlaufen.
let package = Package(
    name: "CompanionCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "CompanionCore", targets: [
            "ChessDomain", "BoardLink", "EngineKit", "Analysis", "Coach", "LichessKit", "ChessComKit", "PlaySession",
        ]),
        // Für die Live-Aktivität, die vom Rest nichts braucht.
        .library(name: "ChessDomain", targets: ["ChessDomain"]),
    ],
    dependencies: [
        .package(url: "https://github.com/chesskit-app/chesskit-swift.git", exact: "0.17.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
    ],
    targets: [
        .target(name: "ChessDomain", dependencies: [.product(name: "ChessKit", package: "chesskit-swift")]),
        .target(name: "BoardLink", dependencies: ["ChessDomain"]),
        .target(name: "EngineKit", dependencies: ["ChessDomain"]),
        .target(name: "Analysis", dependencies: ["ChessDomain", "EngineKit"], resources: [.copy("Resources/openings.tsv"), .copy("Resources/opening-notes.tsv")]),
        .target(name: "Coach", dependencies: ["ChessDomain", "EngineKit", "Analysis"]),
        .target(name: "LichessKit", dependencies: [
            "ChessDomain",
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
        .target(name: "ChessComKit", dependencies: ["ChessDomain"]),
        .target(name: "PlaySession", dependencies: ["ChessDomain", "BoardLink", "EngineKit", "Analysis", "Coach", "LichessKit", "ChessComKit"]),
        .testTarget(name: "ChessDomainTests", dependencies: ["ChessDomain"]),
        .testTarget(name: "BoardLinkTests", dependencies: ["BoardLink"]),
        .testTarget(name: "EngineKitTests", dependencies: ["EngineKit"]),
        .testTarget(name: "AnalysisTests", dependencies: ["Analysis"]),
        .testTarget(name: "CoachTests", dependencies: ["Coach"]),
        .testTarget(name: "LichessKitTests", dependencies: ["LichessKit"]),
        .testTarget(name: "ChessComKitTests", dependencies: ["ChessComKit"]),
        .testTarget(name: "PlaySessionTests", dependencies: ["PlaySession", "LichessKit", "ChessComKit"]),
    ]
)
