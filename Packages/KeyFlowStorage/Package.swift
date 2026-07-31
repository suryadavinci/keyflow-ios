// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyFlowStorage",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowStorage", targets: ["KeyFlowStorage"]),
    ],
    dependencies: [
        .package(path: "../KeyFlowLessons"),
        .package(path: "../KeyFlowMusic"),
    ],
    targets: [
        .target(name: "KeyFlowStorage", dependencies: ["KeyFlowLessons", "KeyFlowMusic"]),
    ]
)
