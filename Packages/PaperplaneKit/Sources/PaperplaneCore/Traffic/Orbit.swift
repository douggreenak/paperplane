import Foundation

/// An orbit as published by CelesTrak, and where it puts the satellite. This is the plain two body motion with the
/// slow turning caused by the Earth's bulge, not the full SGP4 model: good for showing roughly where a space station
/// is from orbits a few days old, and nothing more exact.
struct Orbit: Decodable, Equatable {
    var OBJECT_NAME: String
    var NORAD_CAT_ID: Int
    var EPOCH: String
    /// Revolutions a day.
    var MEAN_MOTION: Double
    /// Half the rate of change of the mean motion, in revolutions a day each day.
    var MEAN_MOTION_DOT: Double?
    var ECCENTRICITY: Double
    var INCLINATION: Double
    var RA_OF_ASC_NODE: Double
    var ARG_OF_PERICENTER: Double
    var MEAN_ANOMALY: Double

    /// The International Space Station and Tiangong. The other entries in the list are parts and visitors of these.
    static let stations = [25544: "International Space Station", 48274: "Tiangong space station"]

    /// Orbits older than this are too stale to draw.
    static let usableFor: TimeInterval = 10 * 86400

    static func decode(_ data: Data) throws -> [Orbit] {
        try JSONDecoder().decode([Orbit].self, from: data).filter { stations[$0.NORAD_CAT_ID] != nil }
    }

    var epoch: Date? {
        let format = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
            .dateTimeSeparator(.standard).time(includingFractionalSeconds: false)
        // Whole seconds are plenty, and the fraction has more digits than the parser takes.
        return try? format.parse(String(EPOCH.prefix(19)))
    }

    /// The point beneath the satellite and its height in meters.
    func position(at date: Date) -> (coordinate: Coordinate, altitude: Double)? {
        guard let epoch, abs(date.timeIntervalSince(epoch)) < Self.usableFor else { return nil }
        let radians = Double.pi / 180
        let mu = 398_600.4418  // km³/s²
        let earth = 6378.137  // km
        let j2 = 1.082_626_68e-3
        let seconds = date.timeIntervalSince(epoch)
        let days = seconds / 86400
        let motion = MEAN_MOTION * 2 * .pi / 86400
        let axis = cbrt(mu / (motion * motion))
        let e = ECCENTRICITY
        let inclination = INCLINATION * radians
        let parameter = axis * (1 - e * e)
        let turning = 1.5 * j2 * pow(earth / parameter, 2) * motion
        let node = RA_OF_ASC_NODE * radians - turning * cos(inclination) * seconds
        let perigee = ARG_OF_PERICENTER * radians + turning * (2 - 2.5 * pow(sin(inclination), 2)) * seconds
        let anomaly = (MEAN_ANOMALY * radians + motion * seconds + (MEAN_MOTION_DOT ?? 0) * days * days * 2 * .pi)
            .truncatingRemainder(dividingBy: 2 * .pi)
        var eccentric = anomaly
        for _ in 0..<8 {
            eccentric -= (eccentric - e * sin(eccentric) - anomaly) / (1 - e * cos(eccentric))
        }
        let trueAnomaly = atan2(sqrt(1 - e * e) * sin(eccentric), cos(eccentric) - e)
        let distance = axis * (1 - e * cos(eccentric))
        let along = perigee + trueAnomaly
        let x = distance * (cos(node) * cos(along) - sin(node) * sin(along) * cos(inclination))
        let y = distance * (sin(node) * cos(along) + cos(node) * sin(along) * cos(inclination))
        let z = distance * sin(along) * sin(inclination)
        // Sidereal time turns the fixed frame into the rotating Earth's.
        let julianDays = date.timeIntervalSince1970 / 86400 + 2_440_587.5 - 2_451_545
        let sidereal = (280.460_618_37 + 360.985_647_366_29 * julianDays) * radians
        let longitude = normalizedLongitude((atan2(y, x) - sidereal) / radians)
        let flattening = 1 / 298.257_223_563
        let latitude = atan2(z, hypot(x, y) * pow(1 - flattening, 2))
        let surface = earth * (1 - flattening * pow(sin(latitude), 2))
        return (Coordinate(latitude: latitude / radians, longitude: longitude), (distance - surface) * 1000)
    }

    func contact(at date: Date) -> OtherContact? {
        guard let name = Self.stations[NORAD_CAT_ID], let now = position(at: date),
            let next = position(at: date.addingTimeInterval(10))
        else { return nil }
        return OtherContact(
            id: "sat-\(NORAD_CAT_ID)", kind: .satellites, name: name, coordinate: now.coordinate,
            course: now.coordinate.bearing(to: next.coordinate),
            speed: now.coordinate.distance(to: next.coordinate) / 10, altitude: now.altitude, time: date)
    }
}
