// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "device_root_signals",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "device-root-signals", targets: ["device_root_signals"]),
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
    ],
    targets: [
        .target(
            name: "device_root_signals",
            dependencies: [.product(name: "FlutterFramework", package: "FlutterFramework")]
        ),
        .testTarget(name: "device_root_signalsTests", dependencies: ["device_root_signals"]),
    ]
)
