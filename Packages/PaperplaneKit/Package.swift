// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PaperplaneKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PaperplaneCore", targets: ["PaperplaneCore"]),
        .library(name: "PaperplaneUI", targets: ["PaperplaneUI"]),
        .library(name: "PaperplaneMap", targets: ["PaperplaneMap"]),
        .library(name: "PaperplaneTrips", targets: ["PaperplaneTrips"]),
    ],
    targets: [
        .target(name: "PaperplaneCore"),
        .target(name: "PaperplaneUI", dependencies: ["PaperplaneCore"]),
        .target(name: "PaperplaneMap", dependencies: ["PaperplaneCore", "PaperplaneUI"]),
        .target(name: "PaperplaneTrips", dependencies: ["PaperplaneCore", "PaperplaneUI"]),
        .testTarget(
            name: "PaperplaneCoreTests",
            dependencies: ["PaperplaneCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "PaperplaneMapTests", dependencies: ["PaperplaneMap"]),
        .testTarget(name: "PaperplaneTripsTests", dependencies: ["PaperplaneTrips"]),
    ]
)
