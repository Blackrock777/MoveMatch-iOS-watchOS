// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MoveMatchCore",
    platforms: [.macOS(.v14), .iOS(.v17), .watchOS(.v10)],
    products: [.library(name: "MoveMatchCore", targets: ["MoveMatchCore"])],
    targets: [
        .target(name: "MoveMatchCore"),
        .testTarget(name: "MoveMatchCoreTests", dependencies: ["MoveMatchCore"])
    ]
)
