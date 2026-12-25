// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GranolaImport",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "granola-import", targets: ["GranolaImportTool"])],
    dependencies: [
        .package(path: "../../Packages/GoatolaKit"),
        .package(path: "../../Packages/GoatolaStore"),
    ],
    targets: [
        .target(name: "GranolaImport", dependencies: ["GoatolaKit", "GoatolaStore"]),
        .executableTarget(name: "GranolaImportTool", dependencies: ["GranolaImport", "GoatolaStore"]),
        .testTarget(name: "GranolaImportTests", dependencies: ["GranolaImport", "GoatolaKit", "GoatolaStore"]),
    ]
)
