// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaAudio",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaAudio", targets: ["GoatolaAudio"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaAudio", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaAudioTests", dependencies: ["GoatolaAudio"]),
    ]
)
