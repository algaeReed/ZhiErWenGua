// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AirPodsProbeKit",
    platforms: [
        .iOS(.v15),
        .macOS(.v14)
    ],
    products: [
        .library(name: "AirPodsProbeKit", targets: ["AirPodsProbeKit"])
    ],
    targets: [
        .target(name: "AirPodsProbeKit")
    ]
)
