import Foundation

/// Where to look to see an aircraft.
public struct SkyPosition: Hashable, Sendable {
    /// Degrees clockwise from true north.
    public var azimuth: Double
    /// Degrees above the horizon. Negative when the curve of the Earth hides it.
    public var elevation: Double
    /// Meters along the line of sight.
    public var slantRange: Double

    /// `observerAltitude` and the aircraft's altitude must be on the same datum. Refraction is ignored.
    public init?(of state: AircraftState, from observer: Coordinate, observerAltitude: Double = 0) {
        guard !state.onGround, let altitude = state.altitude else { return nil }
        let ground = observer.distance(to: state.coordinate)
        let drop = ground * ground / (2 * Coordinate.earthRadiusMeters)
        let height = altitude - observerAltitude - drop
        azimuth = observer.bearing(to: state.coordinate)
        elevation = atan2(height, ground).degrees
        slantRange = hypot(ground, height)
    }

    /// An eight point compass direction for a bearing in degrees.
    public static func compass(_ bearing: Double) -> String {
        let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return directions[((Int((bearing / 45).rounded()) % 8) + 8) % 8]
    }
}
