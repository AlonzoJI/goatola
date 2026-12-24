// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaStore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaStore", targets: ["GoatolaStore"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaStore", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaStoreTests", dependencies: ["GoatolaStore"]),
    ]
)
