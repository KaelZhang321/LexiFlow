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
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", revision: "7e73ea3099706a21cf06e478c4440d1e9cdd0830"),
        .package(url: "https://github.com/mattt/llama.swift.git", revision: "9861a4eff0d3f492f878139312c1fbc2fc68678b")
    ],
    targets: [
        .binaryTarget(
            name: "HarperFFI",
            path: "Libraries/HarperFFI.xcframework"
        ),
        .target(
            name: "LexiFlowCore",
            dependencies: [
                "HarperFFI",
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "LlamaSwift", package: "llama.swift")
            ],
            path: "Sources/LexiFlowCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "LexiFlowApp",
            dependencies: ["LexiFlowCore", .product(name: "FluidAudio", package: "FluidAudio")],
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
