// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlbertCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AlbertCore", targets: ["AlbertCore"]),
    ],
    targets: [
        .target(name: "AlbertCore"),
        .testTarget(name: "AlbertCoreTests", dependencies: ["AlbertCore"]),
    ]
)
