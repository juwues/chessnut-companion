// swift-tools-version: 6.2
import PackageDescription

// Anbindung der nativen Engines. Braucht Apple-Plattformen; die Logik liegt in EngineKit.
let package = Package(
    name: "EngineAdapters",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "EngineAdapters", targets: ["EngineAdapters"]),
    ],
    dependencies: [
        .package(path: "../CompanionCore"),
        .package(url: "https://github.com/Trickfest/StockfishEmbedded.git", exact: "1.18.0"),
        .package(url: "https://github.com/microsoft/onnxruntime-swift-package-manager", exact: "1.24.2"),
    ],
    targets: [
        .target(name: "EngineAdapters", dependencies: [
            .product(name: "CompanionCore", package: "CompanionCore"),
            .product(name: "SFEngine", package: "StockfishEmbedded"),
            .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager"),
        ]),
        .testTarget(
            name: "EngineAdaptersTests",
            dependencies: ["EngineAdapters", .product(name: "CompanionCore", package: "CompanionCore")],
            resources: [.copy("Fixtures")]
        ),
    ]
)
