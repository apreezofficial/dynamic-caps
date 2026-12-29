// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DynamicCaps",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "CapsCore"),
        .executableTarget(name: "DynamicCaps", dependencies: ["CapsCore"]),
        .testTarget(name: "CapsCoreTests", dependencies: ["CapsCore"]),
    ]
)
