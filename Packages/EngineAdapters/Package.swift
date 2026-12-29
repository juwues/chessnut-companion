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
    ],
    targets: [
        // Microsofts eigenes Swift-Paket ist nicht mehr abrufbar. Die iOS-Bibliotheken in
        // diesem Archiv sind bitgleich mit denen aus Microsofts NuGet-Paket 1.24.2.
        // Sie sind statisch. Die App schließt das Framework deshalb vom Einbetten aus
        // (EXCLUDED_SOURCE_FILE_NAMES); bei einer dynamischen Fassung muss das wieder weg.
        .binaryTarget(
            name: "onnxruntime",
            url: "https://github.com/Trickfest/ONNXRuntimeAppleArtifacts/releases/download/v1.24.2/onnxruntime-1.24.2-nuget-apple.zip",
            checksum: "99d4d32b79e4c951a45e322e3c4c5eb08171d9b0199b68dd5c0d4c11a9e32c1d"
        ),
        .target(
            name: "OnnxRuntimeBindings",
            dependencies: ["onnxruntime"],
            path: "ThirdParty/ONNXRuntime/objectivec",
            cxxSettings: [.define("SPM_BUILD")],
            linkerSettings: [
                // Die iOS-Bibliotheken sind statisch und brauchen diese Systemframeworks.
                .linkedFramework("Foundation", .when(platforms: [.iOS])),
                .linkedFramework("CoreFoundation", .when(platforms: [.iOS])),
                .linkedFramework("CoreML", .when(platforms: [.iOS])),
            ]
        ),
        .target(name: "EngineAdapters", dependencies: [
            .product(name: "CompanionCore", package: "CompanionCore"),
            .product(name: "SFEngine", package: "StockfishEmbedded"),
            "OnnxRuntimeBindings",
        ]),
        .testTarget(
            name: "EngineAdaptersTests",
            dependencies: ["EngineAdapters", .product(name: "CompanionCore", package: "CompanionCore")],
            resources: [.copy("Fixtures")]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
