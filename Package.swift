// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacNetworkWidget",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "NetworkWidgetCore",
            targets: ["NetworkWidgetCore"]
        ),
        .executable(
            name: "MacNetworkWidget",
            targets: ["MacNetworkWidget"]
        )
    ],
    targets: [
        .target(
            name: "NetworkWidgetCore",
            path: "Sources/NetworkWidgetCore"
        ),
        .executableTarget(
            name: "MacNetworkWidget",
            dependencies: ["NetworkWidgetCore"],
            path: "Sources/MacNetworkWidget"
        ),
        .testTarget(
            name: "NetworkWidgetCoreTests",
            dependencies: ["NetworkWidgetCore"],
            path: "Tests/NetworkWidgetCoreTests"
        )
    ]
)
