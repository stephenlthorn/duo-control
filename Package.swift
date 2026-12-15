// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DuoControl",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "DuoControlCore"),
        .executableTarget(name: "DuoControl", dependencies: ["DuoControlCore"]),
        .testTarget(name: "DuoControlCoreTests", dependencies: ["DuoControlCore"]),
    ],
    swiftLanguageModes: [.v5]
)
