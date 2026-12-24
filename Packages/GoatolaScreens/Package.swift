// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaScreens",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaScreens", targets: ["GoatolaScreens"]),
        .executable(name: "goatola-screens", targets: ["GoatolaScreensTool"]),
    ],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaScreens", dependencies: ["GoatolaKit"]),
        // Generated slides for the tests and the tool. The app never links this.
        .target(name: "SampleSlides"),
        // Run it through Tool/goatola-screens, which wraps it in a signed app.
        .executableTarget(name: "GoatolaScreensTool", dependencies: ["GoatolaScreens", "GoatolaKit", "SampleSlides"]),
        .testTarget(name: "GoatolaScreensTests", dependencies: ["GoatolaScreens", "SampleSlides"]),
    ]
)
