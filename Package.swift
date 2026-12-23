// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Keymote",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "KeymoteCore", targets: ["KeymoteCore"]),
    ],
    targets: [
        .target(
            name: "KeymoteCore",
            path: "Sources/KeymoteCore"
        ),
        .testTarget(
            name: "KeymoteCoreTests",
            dependencies: ["KeymoteCore"],
            path: "Tests/KeymoteCoreTests"
        ),
    ]
)
