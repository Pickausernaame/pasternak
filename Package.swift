// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pasternak",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Pasternak", targets: ["Pasternak"])],
    targets: [
        .target(name: "PasternakCore"),
        .executableTarget(name: "Pasternak", dependencies: ["PasternakCore"]),
        .testTarget(name: "PasternakCoreTests", dependencies: ["PasternakCore"]),
    ]
)
