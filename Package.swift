// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "BitChordCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "BitChordCore",
            targets: ["BitChordCore"]
        )
    ],
    targets: [
        .target(
            name: "BitChordCore",
            path: "Sources/BitChordCore"
        ),
        .testTarget(
            name: "BitChordCoreTests",
            dependencies: ["BitChordCore"],
            path: "Tests/BitChordCoreTests"
        )
    ]
)
