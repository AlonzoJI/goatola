// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaAudio",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaAudio", targets: ["GoatolaAudio"]),
        .executable(name: "goatola-audio", targets: ["GoatolaAudioTool"]),
    ],
    dependencies: [
        .package(path: "../GoatolaKit"),
        // Exact, because the speech models are pinned to what this version reads. No traits leaves out its
        // text to speech and speaker labels.
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: []),
    ],
    targets: [
        .target(name: "GoatolaAudio", dependencies: ["GoatolaKit", "FluidAudio"]),
        // Run it through Tool/goatola-audio, which wraps it in a signed app so macOS can ask for permission.
        .executableTarget(name: "GoatolaAudioTool", dependencies: ["GoatolaAudio", "GoatolaKit"]),
        .testTarget(name: "GoatolaAudioTests", dependencies: ["GoatolaAudio", "GoatolaAudioTool"]),
    ]
)
