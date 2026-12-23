// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Keymote",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "KeymoteCore", targets: ["KeymoteCore"]),
        .library(name: "KeymoteMac", targets: ["KeymoteMac"]),
    ],
    targets: [
        .target(
            name: "KeymoteCore",
            path: "Sources/KeymoteCore"
        ),
        .target(
            name: "KeymoteMac",
            dependencies: ["KeymoteCore"],
            path: "Sources/KeymoteMac"
        ),
        .testTarget(
            name: "KeymoteCoreTests",
            dependencies: ["KeymoteCore"],
            path: "Tests/KeymoteCoreTests"
        ),
    ]
)
