// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NetAlive",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "NetworkWidgetCore",
            targets: ["NetworkWidgetCore"]
        ),
        .executable(
            name: "NetAlive",
            targets: ["NetAlive"]
        )
    ],
    targets: [
        .target(
            name: "NetworkWidgetCore",
            path: "Sources/NetworkWidgetCore"
        ),
        .executableTarget(
            name: "NetAlive",
            dependencies: ["NetworkWidgetCore"],
            path: "Sources/NetAlive"
        ),
        .testTarget(
            name: "NetworkWidgetCoreTests",
            dependencies: ["NetworkWidgetCore"],
            path: "Tests/NetworkWidgetCoreTests"
        )
    ]
)
