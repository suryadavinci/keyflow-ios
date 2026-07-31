// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyFlowRecognition",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowRecognition", targets: ["KeyFlowRecognition"]),
    ],
    targets: [
        .target(name: "KeyFlowRecognition"),
        .testTarget(name: "KeyFlowRecognitionTests", dependencies: ["KeyFlowRecognition"]),
    ]
)
