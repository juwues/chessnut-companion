// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "check", platforms: [.macOS("26.0")], dependencies: [.package(path: "../../Packages/CompanionCore")],
    targets: [.executableTarget(name: "check", dependencies: [.product(name: "CompanionCore", package: "CompanionCore")])])
