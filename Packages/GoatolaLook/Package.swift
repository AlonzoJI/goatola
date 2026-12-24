// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaLook",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaLook", targets: ["GoatolaLook"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaLook", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaLookTests", dependencies: ["GoatolaLook"]),
    ]
)
