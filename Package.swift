// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Doudizhu",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "DoudizhuCore", targets: ["DoudizhuCore"]), .executable(name: "DoudizhuApp", targets: ["DoudizhuApp"])],
    targets: [
        .target(name: "DoudizhuCore"),
        .executableTarget(name: "DoudizhuApp", dependencies: ["DoudizhuCore"], resources: [.copy("Resources/gaming"), .copy("Resources/cards"), .copy("Resources/art")]),
        .testTarget(name: "DoudizhuCoreTests", dependencies: ["DoudizhuCore"]),
        .testTarget(name: "DoudizhuAppTests", dependencies: ["DoudizhuApp", "DoudizhuCore"])
    ],
    swiftLanguageModes: [.v6]
)
