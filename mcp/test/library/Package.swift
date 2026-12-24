// swift-tools-version: 6.2
import PackageDescription

// Builds made-up libraries with the real GoatolaStore, so the server is tested against the real migrations.
let package = Package(
    name: "MakeLibrary",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../../../Packages/GoatolaKit"),
        .package(path: "../../../Packages/GoatolaStore"),
    ],
    targets: [.executableTarget(name: "MakeLibrary", dependencies: ["GoatolaKit", "GoatolaStore"])]
)
