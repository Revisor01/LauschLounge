// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LampionKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "LampionKit", targets: ["LampionKit"])
    ],
    targets: [
        .target(name: "LampionKit", resources: [.process("Resources")]),
        .testTarget(
            name: "LampionKitTests",
            dependencies: ["LampionKit"],
            resources: [.copy("Fixtures")]
        )
    ]
)
