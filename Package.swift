// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TheCabinet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Cabinet", targets: ["Cabinet"]),
        .executable(name: "cabinet-validate", targets: ["Validate"])
    ],
    targets: [
        .target(name: "CabinetCore"),
        .target(name: "CBinjGB", exclude: ["LICENSE.txt"], publicHeadersPath: "include",
                cSettings: [.define("NDEBUG")]),
        .target(name: "Player", dependencies: ["CBinjGB"]),
        .target(name: "Hardware"),
        .executableTarget(name: "Validate", dependencies: ["CabinetCore"]),
        .executableTarget(name: "Cabinet", dependencies: ["CabinetCore", "Hardware", "Player"]),
        .testTarget(name: "CabinetCoreTests", dependencies: ["CabinetCore"]),
        .testTarget(name: "HardwareTests", dependencies: ["Hardware", "CabinetCore", "Player"]),
        .testTarget(name: "PlayerTests", dependencies: ["Player"]),
        .testTarget(name: "IntegrationTests", dependencies: ["CabinetCore", "Player", "Hardware", "Cabinet"])
    ]
)
