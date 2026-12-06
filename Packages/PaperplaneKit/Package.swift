// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PaperplaneKit",
    platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
    products: [
        .library(name: "PaperplaneCore", targets: ["PaperplaneCore"]),
        .library(name: "PaperplaneUI", targets: ["PaperplaneUI"]),
        .library(name: "PaperplaneMap", targets: ["PaperplaneMap"]),
        .library(name: "PaperplaneTrips", targets: ["PaperplaneTrips"]),
        .library(name: "PaperplaneAirports", targets: ["PaperplaneAirports"]),
    ],
    targets: [
        .target(
            name: "PaperplaneCore",
            resources: [
                .copy("Resources/airlines.tsv"), .copy("Resources/airports.tsv"), .copy("Resources/ontime.tsv"),
                .copy("Resources/schedule.tsv"),
                .copy("Resources/runways.tsv"),
            ]),
        .target(name: "PaperplaneUI", dependencies: ["PaperplaneCore"]),
        .target(name: "PaperplaneMap", dependencies: ["PaperplaneCore", "PaperplaneUI"]),
        .target(name: "PaperplaneAirports", dependencies: ["PaperplaneCore", "PaperplaneUI"]),
        .target(name: "PaperplaneTrips", dependencies: ["PaperplaneCore", "PaperplaneUI", "PaperplaneAirports"]),
        .testTarget(
            name: "PaperplaneCoreTests",
            dependencies: ["PaperplaneCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "PaperplaneAirportsTests", dependencies: ["PaperplaneAirports"]),
        .testTarget(name: "PaperplaneMapTests", dependencies: ["PaperplaneMap"]),
        .testTarget(name: "PaperplaneTripsTests", dependencies: ["PaperplaneTrips"]),
    ]
)
