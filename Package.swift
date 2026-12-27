// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Overnotes",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Overnotes", path: "Sources/Overnotes")
    ]
)
