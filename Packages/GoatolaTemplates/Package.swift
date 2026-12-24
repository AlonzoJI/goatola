// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaTemplates",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaTemplates", targets: ["GoatolaTemplates"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaTemplates", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaTemplatesTests", dependencies: ["GoatolaTemplates"]),
    ]
)
