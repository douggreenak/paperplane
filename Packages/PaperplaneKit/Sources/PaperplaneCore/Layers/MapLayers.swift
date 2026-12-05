import Foundation

/// The latest weather observation at one station, for drawing on the map.
public struct StationWeather: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    public var category: FlightCategory?
    public var raw: String
    /// Degrees the wind blows from. Nil when variable or not reported.
    public var windDirection: Double? = nil
    /// Meters per second.
    public var windSpeed: Double? = nil
    public var temperatureCelsius: Double? = nil

    public func conditions(units: UnitSystem) -> String? {
        var parts: [String] = []
        if let windSpeed {
            if windSpeed == 0 {
                parts.append("Calm")
            } else {
                let from = windDirection.map { "\(Int($0))°" } ?? "variable"
                parts.append("Wind \(from) at \(units.speed(metersPerSecond: windSpeed))")
            }
        }
        if let temperatureCelsius {
            let shown = units == .imperial ? temperatureCelsius * 9 / 5 + 32 : temperatureCelsius
            parts.append("\(Int(shown.rounded())) °\(units == .imperial ? "F" : "C")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A SIGMET: a warning of weather hazardous to aircraft over an area.
public struct HazardArea: Hashable, Sendable, Identifiable {
    public var id: String
    /// As coded by the issuer: `TURB`, `ICE`, `CONVECTIVE`, `VA` and so on.
    public var hazard: String
    /// Meters. Nil when not stated.
    public var floor: Double?
    public var ceiling: Double?
    public var validUntil: Date
    public var raw: String
    public var polygon: [Coordinate]

    public var title: String {
        switch hazard {
        case "CONVECTIVE", "TS": "Thunderstorms"
        case "TURB": "Turbulence"
        case "ICE": "Icing"
        case "VA": "Volcanic ash"
        case "TC": "Tropical cyclone"
        case "MTW": "Mountain wave"
        case "IFR": "Low visibility"
        case "MT OBSC", "MTN OBSCN": "Mountain obscuration"
        default: hazard.capitalized
        }
    }
}

/// A piece of controlled or special use airspace.
public struct AirspaceArea: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case classB, classC, classD, restricted, prohibited, warning, alert, military, other

        /// Flying through needs more than a clearance.
        public var isSpecialUse: Bool {
            switch self {
            case .classB, .classC, .classD: false
            default: true
            }
        }
    }

    public var id: String
    public var name: String
    public var kind: Kind
    /// As published, such as `SFC` or `4,100 ft MSL`.
    public var floor: String
    public var ceiling: String
    public var polygon: [Coordinate]
}

/// The edge of an air traffic control center's area or a flight information region.
public struct ControlBoundary: Hashable, Sendable, Identifiable {
    public var id: String
    /// Such as `ZAN`.
    public var code: String
    public var name: String
    public var isFlightInformationRegion: Bool
    public var polygon: [Coordinate]
}

/// One published stretch of an airway.
public struct AirwaySegment: Hashable, Sendable, Identifiable {
    public var id: String
    /// Such as `V319` or `J501`.
    public var name: String
    public var points: [Coordinate]
}

public protocol MapLayerSource: Sendable {
    func stations(in region: BoundingBox) async throws -> [StationWeather]
    /// Current SIGMETs worldwide.
    func hazards(at date: Date) async throws -> [HazardArea]
    /// United States only.
    func airspace(in region: BoundingBox) async throws -> [AirspaceArea]
    /// Air traffic control center and flight information region edges. United States only.
    func boundaries(in region: BoundingBox) async throws -> [ControlBoundary]
    /// United States only.
    func airways(in region: BoundingBox) async throws -> [AirwaySegment]
    /// Empty where there is no weather to show, or no coverage.
    func imagery(_ kind: ImageryKind, in region: BoundingBox) async throws -> [ImageryCell]
}

extension BoundingBox {
    /// The box around a set of points. Nil when empty. Shapes spanning the antimeridian get the whole longitude range.
    public init?(enclosing points: [Coordinate]) {
        guard let first = points.first else { return nil }
        var south = first.latitude
        var north = first.latitude
        var west = first.longitude
        var east = first.longitude
        for point in points {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
        if east - west > 180 {
            west = -180
            east = 180
        }
        self.init(south: south, west: west, north: north, east: east)
    }

    public func intersects(_ other: BoundingBox) -> Bool {
        splitAtAntimeridian.contains { mine in
            other.splitAtAntimeridian.contains {
                mine.south <= $0.north && mine.north >= $0.south && mine.west <= $0.east && mine.east >= $0.west
            }
        }
    }
}
