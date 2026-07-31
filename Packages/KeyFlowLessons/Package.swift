// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyFlowLessons",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowLessons", targets: ["KeyFlowLessons"]),
    ],
    dependencies: [
        .package(path: "../KeyFlowRecognition"),
        .package(path: "../KeyFlowMusic"),
    ],
    targets: [
        .target(name: "KeyFlowLessons", dependencies: ["KeyFlowRecognition", "KeyFlowMusic"]),
        .testTarget(name: "KeyFlowLessonsTests", dependencies: ["KeyFlowLessons"]),
    ]
)
