// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SiliconClear",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SiliconClearCore",
            targets: ["SiliconClearCore"]
        ),
        .executable(
            name: "SiliconClear",
            targets: ["SiliconClearApp"]
        )
    ],
    targets: [
        .target(
            name: "SiliconClearCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "SiliconClearApp",
            dependencies: ["SiliconClearCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "SiliconClearCoreTests",
            dependencies: ["SiliconClearCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
