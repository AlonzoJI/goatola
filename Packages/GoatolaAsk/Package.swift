// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaAsk",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaAsk", targets: ["GoatolaAsk"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaAsk", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaAskTests", dependencies: ["GoatolaAsk"]),
    ]
)
