// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Overnotes",
    platforms: [.macOS("27.3")],
    targets: [
        .target(name: "OvernotesCore"),
        .target(name: "OvernotesAccessibility", dependencies: ["OvernotesCore"]),
        .executableTarget(name: "Overnotes", dependencies: ["OvernotesCore", "OvernotesAccessibility"]),
        .testTarget(name: "OvernotesCoreTests", dependencies: ["OvernotesCore"]),
        .executableTarget(
            name: "LiveTest", dependencies: ["OvernotesCore", "OvernotesAccessibility"], path: "Tests/LiveTest"),
    ]
)
