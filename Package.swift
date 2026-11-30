// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskBloom",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "DiskBloomCore",
            targets: ["DiskBloomCore"]
        ),
        .executable(
            name: "DiskBloom",
            targets: ["DiskBloomApp"]
        )
    ],
    targets: [
        .target(
            name: "DiskBloomCore",
            path: "Sources/DiskBloomCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "DiskBloomApp",
            dependencies: ["DiskBloomCore"],
            path: "Sources/DiskBloomApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "DiskBloomCoreTests",
            dependencies: ["DiskBloomCore"],
            path: "Tests/DiskBloomCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
