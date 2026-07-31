// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyFlowMusic",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowMusic", targets: ["KeyFlowMusic"]),
    ],
    dependencies: [
        .package(path: "../KeyFlowRecognition"),
    ],
    targets: [
        .target(name: "KeyFlowMusic", dependencies: ["KeyFlowRecognition"]),
        .testTarget(name: "KeyFlowMusicTests", dependencies: ["KeyFlowMusic"]),
    ]
)
