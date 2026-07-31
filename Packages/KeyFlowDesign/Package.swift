// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyFlowDesign",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowDesign", targets: ["KeyFlowDesign"]),
    ],
    dependencies: [
        .package(path: "../KeyFlowRecognition"),
        .package(path: "../KeyFlowLessons"),
        .package(path: "../KeyFlowMusic"),
    ],
    targets: [
        .target(name: "KeyFlowDesign", dependencies: ["KeyFlowRecognition", "KeyFlowLessons", "KeyFlowMusic"]),
    ]
)
