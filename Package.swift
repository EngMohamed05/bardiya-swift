// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "BardiyaMap",
    platforms: [
        // The delegate-based SSE stream and the async client use APIs available
        // from iOS 15 / macOS 12. The core also builds on Linux, where
        // swift-corelibs-foundation has no `URLSession.bytes(for:)`.
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8),
    ],
    products: [
        .library(
            name: "BardiyaMap",
            targets: ["BardiyaMap"]
        ),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "BardiyaMap",
            dependencies: [],
            path: "Sources/BardiyaMap"
        ),
        .testTarget(
            name: "BardiyaMapTests",
            dependencies: ["BardiyaMap"],
            path: "Tests/BardiyaMapTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
