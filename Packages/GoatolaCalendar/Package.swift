// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaCalendar",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaCalendar", targets: ["GoatolaCalendar"]),
        .executable(name: "goatola-calendar", targets: ["GoatolaCalendarTool"]),
    ],
    dependencies: [.package(path: "../GoatolaKit")],
    targets: [
        .target(name: "GoatolaCalendar", dependencies: ["GoatolaKit"]),
        // Run it through Tool/goatola-calendar, which wraps it in a signed app so macOS can ask for permission.
        .executableTarget(name: "GoatolaCalendarTool", dependencies: ["GoatolaCalendar", "GoatolaKit"]),
        .testTarget(name: "GoatolaCalendarTests", dependencies: ["GoatolaCalendar", "GoatolaKit"]),
    ]
)
