// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaAudio",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaAudio", targets: ["GoatolaAudio"]),
        .executable(name: "goatola-audio", targets: ["GoatolaAudioTool"]),
    ],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaAudio", dependencies: ["GoatolaKit"]),
        // Run it through Tool/goatola-audio, which wraps it in a signed app so macOS can ask for permission.
        .executableTarget(name: "GoatolaAudioTool", dependencies: ["GoatolaAudio", "GoatolaKit"]),
        .testTarget(name: "GoatolaAudioTests", dependencies: ["GoatolaAudio", "GoatolaAudioTool"]),
    ]
)
