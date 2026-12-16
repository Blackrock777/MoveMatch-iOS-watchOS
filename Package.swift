// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MoveMatchCore",
    platforms: [.macOS(.v14), .iOS(.v17), .watchOS(.v10)],
    products: [
        .library(name: "MoveMatchCore", targets: ["MoveMatchCore"]),
        .executable(name: "MoveMatchReplay", targets: ["MoveMatchReplay"])
    ],
    targets: [
        .target(name: "MoveMatchCore"),
        .executableTarget(name: "MoveMatchReplay", dependencies: ["MoveMatchCore"], path: "Scripts/MotionReplay"),
        .testTarget(name: "MoveMatchCoreTests", dependencies: ["MoveMatchCore"])
    ]
)
