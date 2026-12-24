// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GoatolaCalendar",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GoatolaCalendar", targets: ["GoatolaCalendar"]),
        .executable(name: "goatola-calendar", targets: ["GoatolaCalendarTool"]),
    ],
    dependencies: [.package(path: "../GoatolaKit"), .package(path: "../GoatolaStore")],
    targets: [
        .target(name: "GoatolaCalendar", dependencies: ["GoatolaKit"]),
        // Run it through Tool/goatola-calendar, which wraps it in a signed app so macOS can show its
        // reminders.
        .executableTarget(
            name: "GoatolaCalendarTool", dependencies: ["GoatolaCalendar", "GoatolaKit", "GoatolaStore"]),
        .testTarget(name: "GoatolaCalendarTests", dependencies: ["GoatolaCalendar", "GoatolaKit"]),
    ]
)
