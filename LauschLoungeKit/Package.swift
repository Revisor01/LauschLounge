// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LauschLoungeKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "LauschLoungeKit", targets: ["LauschLoungeKit"])
    ],
    targets: [
        .target(name: "LauschLoungeKit", resources: [.process("Resources")]),
        .testTarget(
            name: "LauschLoungeKitTests",
            dependencies: ["LauschLoungeKit"],
            resources: [.copy("Fixtures")]
        )
    ]
)
