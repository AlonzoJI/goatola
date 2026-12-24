// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaKit",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaKit", targets: ["GoatolaKit"])],
    targets: [
        .target(name: "GoatolaKit"),
        .testTarget(name: "GoatolaKitTests", dependencies: ["GoatolaKit"]),
    ]
)
