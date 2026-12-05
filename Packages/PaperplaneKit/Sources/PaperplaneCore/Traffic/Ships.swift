import Foundation

/// Ship positions from Fintraffic's open AIS service, CC BY 4.0.
enum ShipData {
    /// Kilometers. Wider views only get the ships around their middle.
    static let largestRadius = 150.0

    static func url(center: Coordinate, radius meters: Double, now: Date) -> URL {
        URL(string: "https://meri.digitraffic.fi/api/ais/v1/locations")!.appending(queryItems: [
            .init(name: "latitude", value: String(format: "%.3f", center.latitude)),
            .init(name: "longitude", value: String(format: "%.3f", center.longitude)),
            .init(name: "radius", value: String(format: "%.0f", min(largestRadius, max(1, meters / 1000)))),
            // Reports from the last ten minutes, in milliseconds.
            .init(name: "from", value: String(Int((now.timeIntervalSince1970 - 600) * 1000))),
        ])
    }

    private struct Collection: Decodable {
        var features: [Feature]
    }

    private struct Feature: Decodable {
        struct Geometry: Decodable { var coordinates: [Double] }
        struct Properties: Decodable {
            var sog: Double?
            var cog: Double?
            var timestampExternal: Double?
        }
        var mmsi: Int
        var geometry: Geometry
        var properties: Properties
    }

    static func decode(_ data: Data) throws -> [OtherContact] {
        try JSONDecoder().decode(Collection.self, from: data).features.compactMap { feature in
            let point = feature.geometry.coordinates
            guard point.count >= 2, let time = feature.properties.timestampExternal else { return nil }
            // AIS uses 102.3 knots and 360 degrees for "not known".
            let speed = feature.properties.sog.flatMap { $0 < 102.3 ? $0 : nil }
            return OtherContact(
                id: "ais-\(feature.mmsi)", kind: .ships, name: "Ship \(feature.mmsi)",
                coordinate: Coordinate(latitude: point[1], longitude: point[0]),
                course: feature.properties.cog.flatMap { $0 < 360 ? $0 : nil },
                speed: speed.map { $0 * UnitConversion.metersPerSecondPerKnot },
                time: Date(timeIntervalSince1970: time / 1000))
        }
    }
}
