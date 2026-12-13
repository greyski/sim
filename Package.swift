// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SIM",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "SIMCore", targets: ["SIMCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.17.0"),
    ],
    targets: [
        .target(name: "SIMCore", path: "Sources/SIMCore"),
        .executableTarget(name: "SIM", dependencies: ["SIMCore"], path: "Sources/SIM"),
        .testTarget(
            name: "SIMTests",
            dependencies: [
                "SIM",
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            path: "Tests/SIMTests",
            exclude: ["__Snapshots__"]
        ),
    ]
)
