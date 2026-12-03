// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SIM",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.17.0"),
    ],
    targets: [
        .executableTarget(name: "SIM", path: "Sources/SIM"),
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
