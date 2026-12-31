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
        .executable(name: "KeymoteApp", targets: ["KeymoteApp"]),
    ],
    targets: [
        .target(
            name: "KeymoteCore",
            path: "Sources/KeymoteCore",
            resources: [
                .copy("Resources/Localization"),
            ]
        ),
        .target(
            name: "KeymoteMac",
            dependencies: ["KeymoteCore"],
            path: "Sources/KeymoteMac"
        ),
        .executableTarget(
            name: "KeymoteApp",
            dependencies: ["KeymoteCore", "KeymoteMac"],
            path: "Sources/KeymoteApp",
            resources: [
                .copy("Resources/Icons"),
            ]
        ),
        .testTarget(
            name: "KeymoteCoreTests",
            dependencies: ["KeymoteCore"],
            path: "Tests/KeymoteCoreTests"
        ),
        .testTarget(
            name: "KeymoteMacTests",
            dependencies: ["KeymoteCore", "KeymoteMac"],
            path: "Tests/KeymoteMacTests"
        ),
    ]
)
