// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EarWatch",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "EarWatch", targets: ["EarWatch"]),
    ],
    targets: [
        // Pure core: protocol session and live view state. No UI or networking frameworks.
        .target(name: "EarWatchCore"),
        // macOS app: thin adapters (UDP transport, rendering, writers, persistence) and SwiftUI.
        .executableTarget(name: "EarWatch", dependencies: ["EarWatchCore"]),
        .testTarget(
            name: "EarWatchCoreTests",
            dependencies: ["EarWatchCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
