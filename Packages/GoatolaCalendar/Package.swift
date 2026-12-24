// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaCalendar",
    platforms: [.macOS(.v26)],
    products: [.library(name: "GoatolaCalendar", targets: ["GoatolaCalendar"])],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaCalendar", dependencies: ["GoatolaKit"]),
        .testTarget(name: "GoatolaCalendarTests", dependencies: ["GoatolaCalendar"]),
    ]
)
