// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PaperplaneServer",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(name: "PaperplaneKit", path: "../Packages/PaperplaneKit"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.29.0"),
    ],
    targets: [
        .target(
            name: "PaperplaneServerKit",
            dependencies: [
                .product(name: "PaperplaneCore", package: "PaperplaneKit"),
                .product(name: "Hummingbird", package: "hummingbird"),
            ]
        ),
        .executableTarget(name: "paperplane-server", dependencies: ["PaperplaneServerKit"]),
        .testTarget(
            name: "PaperplaneServerKitTests",
            dependencies: [
                "PaperplaneServerKit",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
            ]
        ),
    ]
)
