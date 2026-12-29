// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LexiFlow",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "LexiFlowCore", targets: ["LexiFlowCore"]),
        .executable(name: "LexiFlowApp", targets: ["LexiFlowApp"])
    ],
    targets: [
        .target(
            name: "LexiFlowCore",
            path: "Sources/LexiFlowCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "LexiFlowApp",
            dependencies: ["LexiFlowCore"],
            path: "Sources/LexiFlowApp",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "LexiFlowCoreTests",
            dependencies: ["LexiFlowCore"],
            path: "Tests/LexiFlowCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
