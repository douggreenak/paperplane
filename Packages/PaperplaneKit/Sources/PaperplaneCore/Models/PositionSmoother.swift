import Foundation

/// Hides the jump when a fresh position report replaces a dead-reckoned guess. The aircraft is drawn where the old
/// guess had it and eases onto the new one over a few seconds, as on other live maps.
public struct PositionSmoother: Sendable {
    private struct Offset: Sendable {
        var latitude: Double
        var longitude: Double
        var start: Date
    }

    /// Seconds the correction takes.
    public static let duration: TimeInterval = 3
    /// Corrections smaller than this are not worth drawing, and larger ones are real jumps, such as a bad report.
    static let range: ClosedRange<Double> = 15...5_000

    private var offsets: [ICAO24: Offset] = [:]

    public init() {}

    /// Notes that an aircraft shown at `shown` should now be at `target`.
    public mutating func absorb(_ id: ICAO24, shown: Coordinate, target: Coordinate, at date: Date) {
        guard Self.range.contains(shown.distance(to: target)) else {
            offsets[id] = nil
            return
        }
        var longitude = shown.longitude - target.longitude
        if longitude > 180 { longitude -= 360 }
        if longitude < -180 { longitude += 360 }
        offsets[id] = Offset(latitude: shown.latitude - target.latitude, longitude: longitude, start: date)
    }

    /// Where to draw an aircraft whose best estimate is `coordinate`.
    public func smoothed(_ id: ICAO24, _ coordinate: Coordinate, at date: Date) -> Coordinate {
        guard let offset = offsets[id] else { return coordinate }
        let t = date.timeIntervalSince(offset.start) / Self.duration
        guard t < 1 else { return coordinate }
        let remaining = 1 - max(0, t) * max(0, t) * (3 - 2 * max(0, t))
        return Coordinate(
            latitude: coordinate.latitude + offset.latitude * remaining,
            longitude: coordinate.longitude + offset.longitude * remaining)
    }

    public mutating func forget(_ id: ICAO24) {
        offsets[id] = nil
    }
}
