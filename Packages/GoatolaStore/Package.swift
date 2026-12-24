// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaStore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaStore", targets: ["GoatolaStore"])],
    dependencies: [
        .package(path: "../GoatolaKit"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.1"),
    ],
    targets: [
        .target(name: "GoatolaStore", dependencies: ["GoatolaKit", .product(name: "GRDB", package: "GRDB.swift")]),
        .testTarget(
            name: "GoatolaStoreTests",
            dependencies: ["GoatolaStore", "GoatolaKit", .product(name: "GRDB", package: "GRDB.swift")]),
    ]
)
