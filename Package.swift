// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Pasternak",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Pasternak", targets: ["Pasternak"]),
        .executable(name: "pasternak-cli", targets: ["pasternak-cli"]),
    ],
    dependencies: [
        // The only third-party dependency: signed, opt-in app updates.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"),
    ],
    targets: [
        .target(name: "PasternakCore"),
        .executableTarget(
            name: "Pasternak",
            dependencies: ["PasternakCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "pasternak-cli", dependencies: ["PasternakCore"]),
        .testTarget(name: "PasternakCoreTests", dependencies: ["PasternakCore"]),
    ]
)
