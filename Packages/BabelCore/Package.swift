// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BabelCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "BabelCore", targets: ["BabelCore"]),
        .executable(name: "babel", targets: ["babel"]),
    ],
    targets: [
        .target(name: "BabelCore"),
        .executableTarget(name: "babel", dependencies: ["BabelCore"]),
        .testTarget(name: "BabelCoreTests", dependencies: ["BabelCore"]),
    ]
)
