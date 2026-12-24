// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaNotes",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaNotes", targets: ["GoatolaNotes"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaNotes", dependencies: ["GoatolaKit"]),
        .testTarget(
            name: "GoatolaNotesTests", dependencies: ["GoatolaNotes"], resources: [.copy("Fixtures")]),
    ]
)
