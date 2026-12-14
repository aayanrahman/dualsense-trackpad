// swift-tools-version: 5.9
import PackageDescription

var products: [Product] = [
    .library(
        name: "TrackpadCore",
        targets: ["TrackpadCore"]
    ),
]

var targets: [Target] = [
    .target(
        name: "TrackpadCore",
        dependencies: []
    ),
    .testTarget(
        name: "TrackpadCoreTests",
        dependencies: ["TrackpadCore"]
    ),
]

#if os(macOS)
products.append(
    .executable(
        name: "DualSenseTrackpad",
        targets: ["DualSenseTrackpad"]
    )
)

targets.append(
    .executableTarget(
        name: "DualSenseTrackpad",
        dependencies: ["TrackpadCore"],
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("ApplicationServices"),
            .linkedFramework("CoreGraphics"),
            .linkedFramework("GameController"),
            .linkedFramework("IOKit"),
            .linkedFramework("SwiftUI"),
        ]
    )
)
#endif

let package = Package(
    name: "DualSenseTrackpad",
    platforms: [
        .macOS(.v14),
    ],
    products: products,
    targets: targets
)
