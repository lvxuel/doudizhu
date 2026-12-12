// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Doudizhu",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "DoudizhuCore", targets: ["DoudizhuCore"]), .executable(name: "DoudizhuApp", targets: ["DoudizhuApp"])],
    dependencies: [
        .package(path: "../../CardTableKit")
    ],
    targets: [
        .target(
            name: "DoudizhuCore",
            dependencies: [.product(name: "CardTableKitCore", package: "CardTableKit")]
        ),
        .executableTarget(
            name: "DoudizhuApp",
            dependencies: [
                "DoudizhuCore",
                .product(name: "CardTableKit", package: "CardTableKit")
            ],
            resources: [.copy("Resources/art")]
        ),
        .testTarget(
            name: "DoudizhuCoreTests",
            dependencies: [
                "DoudizhuCore",
                .product(name: "CardTableKitCore", package: "CardTableKit")
            ]
        ),
        .testTarget(
            name: "DoudizhuAppTests",
            dependencies: [
                "DoudizhuApp",
                "DoudizhuCore",
                .product(name: "CardTableKit", package: "CardTableKit")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
