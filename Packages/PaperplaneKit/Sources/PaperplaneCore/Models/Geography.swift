import Foundation

/// A WGS84 coordinate in decimal degrees.
public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    static let earthRadiusMeters = 6_371_008.8

    /// Great-circle distance in meters.
    public func distance(to other: Coordinate) -> Double {
        let lat1 = latitude.radians
        let lat2 = other.latitude.radians
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude).radians
        let a = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 2 * Self.earthRadiusMeters * asin(min(1, sqrt(a)))
    }

    /// Initial great-circle bearing to `other`, in degrees clockwise from north (0..<360).
    public func bearing(to other: Coordinate) -> Double {
        let lat1 = latitude.radians
        let lat2 = other.latitude.radians
        let dLon = (other.longitude - longitude).radians
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x).degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Points along the great circle to `other`, including both ends.
    public func greatCircle(to other: Coordinate, segments: Int = 64) -> [Coordinate] {
        let total = distance(to: other)
        guard total > 1, segments > 1 else { return [self, other] }
        var points = [self]
        var current = self
        for step in 1..<segments {
            // Re-aim each step: the bearing changes along a great circle.
            let remaining = Double(segments - step + 1)
            current = current.moved(by: current.distance(to: other) / remaining, bearing: current.bearing(to: other))
            points.append(current)
        }
        points.append(other)
        return points
    }

    /// The point reached by travelling `meters` along the great circle starting at `bearing` degrees.
    public func moved(by meters: Double, bearing: Double) -> Coordinate {
        let d = meters / Self.earthRadiusMeters
        let b = bearing.radians
        let lat1 = latitude.radians
        let lon1 = longitude.radians
        let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b))
        let lon2 = lon1 + atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
        return Coordinate(latitude: lat2.degrees, longitude: normalizedLongitude(lon2.degrees))
    }
}

/// Wraps a longitude into -180..<180.
public func normalizedLongitude(_ longitude: Double) -> Double {
    let wrapped = (longitude + 180).truncatingRemainder(dividingBy: 360)
    return (wrapped < 0 ? wrapped + 360 : wrapped) - 180
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}

/// A latitude/longitude box. `west > east` means the box crosses the antimeridian.
public struct BoundingBox: Codable, Hashable, Sendable {
    public var south: Double
    public var west: Double
    public var north: Double
    public var east: Double

    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south
        self.west = west
        self.north = north
        self.east = east
    }

    public init(center: Coordinate, latitudeSpan: Double, longitudeSpan: Double) {
        south = max(-90, center.latitude - latitudeSpan / 2)
        north = min(90, center.latitude + latitudeSpan / 2)
        if longitudeSpan >= 360 {
            west = -180
            east = 180
        } else {
            west = normalizedLongitude(center.longitude - longitudeSpan / 2)
            east = normalizedLongitude(center.longitude + longitudeSpan / 2)
        }
    }

    public static let world = BoundingBox(south: -90, west: -180, north: 90, east: 180)

    public var crossesAntimeridian: Bool { west > east }

    public var latitudeSpan: Double { north - south }

    public var longitudeSpan: Double { crossesAntimeridian ? 360 - west + east : east - west }

    public var center: Coordinate {
        Coordinate(
            latitude: (south + north) / 2,
            longitude: normalizedLongitude(west + longitudeSpan / 2)
        )
    }

    public func contains(_ c: Coordinate) -> Bool {
        guard c.latitude >= south, c.latitude <= north else { return false }
        if crossesAntimeridian {
            return c.longitude >= west || c.longitude <= east
        }
        return c.longitude >= west && c.longitude <= east
    }

    /// True when `other` lies entirely inside this box.
    public func contains(_ other: BoundingBox) -> Bool {
        guard other.south >= south, other.north <= north else { return false }
        if longitudeSpan >= 360 { return true }
        let offset = normalizedLongitude(other.west - west)
        let eastward = offset < 0 ? offset + 360 : offset
        return eastward + other.longitudeSpan <= longitudeSpan + 1e-9
    }

    public func scaled(by factor: Double) -> BoundingBox {
        BoundingBox(center: center, latitudeSpan: latitudeSpan * factor, longitudeSpan: longitudeSpan * factor)
    }

    /// Splits a box that crosses the antimeridian into two that don't.
    public var splitAtAntimeridian: [BoundingBox] {
        guard crossesAntimeridian else { return [self] }
        return [
            BoundingBox(south: south, west: west, north: north, east: 180),
            BoundingBox(south: south, west: -180, north: north, east: east),
        ]
    }

    /// Radius in meters of a circle around `center` that covers the whole box.
    public var enclosingRadius: Double {
        if longitudeSpan >= 180 { return .pi * Coordinate.earthRadiusMeters }
        let c = center
        let corners = [(south, west), (south, east), (north, west), (north, east)]
        return corners.map { c.distance(to: Coordinate(latitude: $0.0, longitude: $0.1)) }.max() ?? 0
    }
}
