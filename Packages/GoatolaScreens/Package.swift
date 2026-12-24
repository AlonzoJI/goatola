// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaScreens",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaScreens", targets: ["GoatolaScreens"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaScreens", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaScreensTests", dependencies: ["GoatolaScreens"]),
    ]
)
