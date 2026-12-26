// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaVideos",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaVideos", targets: ["GoatolaVideos"]),
        .executable(name: "goatola-video", targets: ["GoatolaVideosTool"]),
    ],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaVideos", dependencies: ["GoatolaKit"]),
        .executableTarget(name: "GoatolaVideosTool", dependencies: ["GoatolaVideos", "GoatolaKit"]),
        .testTarget(
            name: "GoatolaVideosTests", dependencies: ["GoatolaVideos", "GoatolaKit"], resources: [.copy("Fixtures")]),
    ]
)
