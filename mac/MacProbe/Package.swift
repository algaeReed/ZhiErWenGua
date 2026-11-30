// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacProbe",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../ios/AirPodsProbeKit")
    ],
    targets: [
        .executableTarget(
            name: "MacProbe",
            dependencies: [
                .product(name: "AirPodsProbeKit", package: "AirPodsProbeKit")
            ]
        )
    ]
)
