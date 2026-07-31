// swift-tools-version: 5.9
import PackageDescription

#if os(Linux)
let package = Package(
    name: "KeyFlow",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KeyFlowRecognition", targets: ["KeyFlowRecognition"]),
        .library(name: "KeyFlowLessons", targets: ["KeyFlowLessons"]),
        .library(name: "KeyFlowMusic", targets: ["KeyFlowMusic"]),
    ],
    targets: [
        .target(
            name: "KeyFlowRecognition",
            dependencies: [],
            path: "Packages/KeyFlowRecognition/Sources/KeyFlowRecognition"
        ),
        .testTarget(
            name: "KeyFlowRecognitionTests",
            dependencies: ["KeyFlowRecognition"],
            path: "Packages/KeyFlowRecognition/Tests/KeyFlowRecognitionTests",
            resources: [.process("Fixtures")]
        ),
        .target(
            name: "KeyFlowMusic",
            dependencies: ["KeyFlowRecognition"],
            path: "Packages/KeyFlowMusic/Sources/KeyFlowMusic",
            exclude: ["Views"]
        ),
        .testTarget(
            name: "KeyFlowMusicTests",
            dependencies: ["KeyFlowMusic"],
            path: "Packages/KeyFlowMusic/Tests/KeyFlowMusicTests"
        ),
        .target(
            name: "KeyFlowLessons",
            dependencies: ["KeyFlowRecognition", "KeyFlowMusic"],
            path: "Packages/KeyFlowLessons/Sources/KeyFlowLessons"
        ),
        .testTarget(
            name: "KeyFlowLessonsTests",
            dependencies: ["KeyFlowLessons"],
            path: "Packages/KeyFlowLessons/Tests/KeyFlowLessonsTests"
        ),
    ]
)
#else
let package = Package(
    name: "KeyFlow",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KeyFlowRecognition", targets: ["KeyFlowRecognition"]),
        .library(name: "KeyFlowLessons", targets: ["KeyFlowLessons"]),
        .library(name: "KeyFlowMusic", targets: ["KeyFlowMusic"]),
        .library(name: "KeyFlowStorage", targets: ["KeyFlowStorage"]),
        .library(name: "KeyFlowDesign", targets: ["KeyFlowDesign"]),
    ],
    targets: [
        .target(
            name: "KeyFlowRecognition",
            dependencies: [],
            path: "Packages/KeyFlowRecognition/Sources/KeyFlowRecognition"
        ),
        .testTarget(
            name: "KeyFlowRecognitionTests",
            dependencies: ["KeyFlowRecognition"],
            path: "Packages/KeyFlowRecognition/Tests/KeyFlowRecognitionTests",
            resources: [.process("Fixtures")]
        ),
        .target(
            name: "KeyFlowMusic",
            dependencies: ["KeyFlowRecognition"],
            path: "Packages/KeyFlowMusic/Sources/KeyFlowMusic"
        ),
        .testTarget(
            name: "KeyFlowMusicTests",
            dependencies: ["KeyFlowMusic"],
            path: "Packages/KeyFlowMusic/Tests/KeyFlowMusicTests"
        ),
        .target(
            name: "KeyFlowLessons",
            dependencies: ["KeyFlowRecognition", "KeyFlowMusic"],
            path: "Packages/KeyFlowLessons/Sources/KeyFlowLessons"
        ),
        .testTarget(
            name: "KeyFlowLessonsTests",
            dependencies: ["KeyFlowLessons"],
            path: "Packages/KeyFlowLessons/Tests/KeyFlowLessonsTests"
        ),
        .target(
            name: "KeyFlowStorage",
            dependencies: ["KeyFlowLessons", "KeyFlowMusic"],
            path: "Packages/KeyFlowStorage/Sources/KeyFlowStorage"
        ),
        .target(
            name: "KeyFlowDesign",
            dependencies: ["KeyFlowLessons", "KeyFlowMusic"],
            path: "Packages/KeyFlowDesign/Sources/KeyFlowDesign"
        ),
    ]
)
#endif
