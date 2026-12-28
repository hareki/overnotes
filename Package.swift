// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Overnotes",
    platforms: [.macOS("27.3")],
    targets: [
        .target(name: "OvernotesCore"),
        .executableTarget(name: "Overnotes", dependencies: ["OvernotesCore"]),
        .testTarget(name: "OvernotesCoreTests", dependencies: ["OvernotesCore"]),
        .executableTarget(name: "LiveTest", dependencies: ["OvernotesCore"], path: "Tests/LiveTest"),
    ]
)
