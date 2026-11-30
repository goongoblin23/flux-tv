// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "IPTVCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
        .tvOS(.v18),
    ],
    products: [
        .library(name: "IPTVCore", targets: ["IPTVCore"]),
    ],
    targets: [
        .target(name: "IPTVCore"),
        .testTarget(
            name: "IPTVCoreTests",
            dependencies: ["IPTVCore"]
        ),
    ]
)
