import Foundation

/// Low-precision solar position (about 0.01°), enough to draw the day/night line.
public enum Solar {
    /// The point on Earth with the sun directly overhead.
    public static func subsolarPoint(at date: Date) -> Coordinate {
        // Days since J2000.0.
        let n = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545.0
        let meanLongitude = 280.460 + 0.9856474 * n
        let anomaly = (357.528 + 0.9856003 * n).radians
        let ecliptic = (meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)).radians
        let obliquity = (23.439 - 0.0000004 * n).radians
        let declination = asin(sin(obliquity) * sin(ecliptic))
        let rightAscension = atan2(cos(obliquity) * sin(ecliptic), cos(ecliptic)).degrees
        let siderealTime = 280.46061837 + 360.98564736629 * n
        return Coordinate(
            latitude: declination.degrees,
            longitude: normalizedLongitude(rightAscension - siderealTime)
        )
    }

    /// The night side as polygons in longitude strips, which map renderers handle better than
    /// one shape spanning the whole world. Latitudes are limited to ±85°.
    public static func nightPolygons(at date: Date, stripWidth: Double = 90, step: Double = 3) -> [[Coordinate]] {
        let sun = subsolarPoint(at: date)
        // At an equinox the terminator runs through the poles; nudge to keep the formula finite.
        let declination = abs(sun.latitude) < 0.1 ? (sun.latitude < 0 ? -0.1 : 0.1) : sun.latitude
        let darkPole: Double = declination > 0 ? -85 : 85

        func terminatorLatitude(_ longitude: Double) -> Double {
            let hourAngle = (longitude - sun.longitude).radians
            return min(85, max(-85, atan(-cos(hourAngle) / tan(declination.radians)).degrees))
        }

        return stride(from: -180.0, to: 180.0, by: stripWidth).map { west in
            let east = min(180, west + stripWidth)
            var points = stride(from: west, through: east, by: step).map {
                Coordinate(latitude: terminatorLatitude($0), longitude: $0)
            }
            points.append(Coordinate(latitude: darkPole, longitude: east))
            points.append(Coordinate(latitude: darkPole, longitude: west))
            return points
        }
    }
}
