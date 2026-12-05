// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Pasternak",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Pasternak", targets: ["Pasternak"]),
        .executable(name: "pasternak-cli", targets: ["pasternak-cli"]),
    ],
    targets: [
        .target(name: "PasternakCore"),
        .executableTarget(name: "Pasternak", dependencies: ["PasternakCore"]),
        .executableTarget(name: "pasternak-cli", dependencies: ["PasternakCore"]),
        .testTarget(name: "PasternakCoreTests", dependencies: ["PasternakCore"]),
    ]
)
