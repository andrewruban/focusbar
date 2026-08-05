// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusData",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FocusData", targets: ["FocusData"]),
    ],
    dependencies: [
        .package(path: "../FocusCore"),
    ],
    targets: [
        .target(
            name: "FocusData",
            dependencies: ["FocusCore"]
        ),
        .testTarget(
            name: "FocusDataTests",
            dependencies: ["FocusData"]
        ),
    ]
)
