import Foundation

extension Airport {
    public var code: String { iata ?? icao ?? "—" }

    public var timeZone: TimeZone? { timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) }
}

/// Converts between an instant and the time shown on an airport's clocks.
///
/// A "wall time" is a `Date` whose UTC reading equals the local reading. It lets someone type 08:00
/// before the airport, and so the time zone, has been chosen.
public enum WallClock {
    public static let utc = TimeZone(identifier: "UTC")!

    public static func instant(fromWall wall: Date, in zone: TimeZone) -> Date {
        var source = Calendar(identifier: .gregorian)
        source.timeZone = utc
        var target = Calendar(identifier: .gregorian)
        target.timeZone = zone
        let parts = source.dateComponents([.year, .month, .day, .hour, .minute], from: wall)
        return target.date(from: parts) ?? wall
    }

    public static func wall(from instant: Date, in zone: TimeZone) -> Date {
        instant.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: instant)))
    }
}

public struct TimelineEvent: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case boarding, departure, arrival
    }

    public var kind: Kind
    public var time: Date
    public var airport: Airport
    public var isPast: Bool

    public var id: Kind { kind }
}

extension Flight {
    /// Assumed lead time, since no free feed publishes boarding times.
    public static let boardingLead: TimeInterval = 40 * 60

    public var departureTime: Date? { origin.times.best }
    /// With no arrival update of its own, a departure update moves the arrival by the same amount.
    public var arrivalTime: Date? {
        destination.times.actual ?? destination.times.estimated
            ?? destination.times.scheduled.map { $0.addingTimeInterval(origin.times.delay ?? 0) }
    }

    public var duration: TimeInterval? {
        guard let departureTime, let arrivalTime else { return nil }
        return arrivalTime.timeIntervalSince(departureTime)
    }

    /// Great-circle distance in meters.
    public var distance: Double { origin.airport.coordinate.distance(to: destination.airport.coordinate) }

    /// What the times say should be happening. Cancellations and diversions are kept as stored.
    public func expectedStatus(at now: Date) -> FlightStatus {
        if status == .cancelled || status == .diverted { return status }
        guard let departureTime, let arrivalTime else { return status }
        if now < departureTime.addingTimeInterval(-Self.boardingLead) { return .scheduled }
        if now < departureTime { return .boarding }
        if now < arrivalTime { return .enRoute }
        return .arrived
    }

    public func timeline(at now: Date) -> [TimelineEvent] {
        var events: [TimelineEvent] = []
        if let departureTime {
            let boarding = departureTime.addingTimeInterval(-Self.boardingLead)
            events.append(
                TimelineEvent(kind: .boarding, time: boarding, airport: origin.airport, isPast: boarding <= now))
            events.append(
                TimelineEvent(
                    kind: .departure, time: departureTime, airport: origin.airport, isPast: departureTime <= now))
        }
        if let arrivalTime {
            events.append(
                TimelineEvent(
                    kind: .arrival, time: arrivalTime, airport: destination.airport, isPast: arrivalTime <= now))
        }
        return events
    }

    /// A flight stays in "upcoming" until a few hours after it should have landed.
    public func isPast(at now: Date) -> Bool {
        guard let end = arrivalTime ?? departureTime?.addingTimeInterval(86_400) else { return false }
        return end.addingTimeInterval(3 * 3600) < now
    }

    /// Callsigns repeat daily, so live data is only this flight's near its own times.
    public func isLiveTrackable(at now: Date) -> Bool {
        guard status != .cancelled, let departureTime, let arrivalTime else { return false }
        return now >= departureTime.addingTimeInterval(-3600) && now <= arrivalTime.addingTimeInterval(3 * 3600)
    }

    /// The window in which it's worth looking for the incoming aircraft.
    public func isInboundTrackable(at now: Date) -> Bool {
        guard status != .cancelled, registration != nil, let departureTime else { return false }
        return now >= departureTime.addingTimeInterval(-86_400) && now < departureTime
    }
}

/// Position along a flight, estimated from where the aircraft is now.
public struct FlightProgress: Hashable, Sendable {
    /// 0 at the origin, 1 at the destination.
    public var fraction: Double
    /// Meters left in a straight line.
    public var remaining: Double
    /// Rough arrival from current ground speed. It ignores routing, descent and holding.
    public var estimatedArrival: Date?

    public init(flight: Flight, state: AircraftState, now: Date) {
        let flown = flight.origin.airport.coordinate.distance(to: state.coordinate)
        let left = state.coordinate.distance(to: flight.destination.airport.coordinate)
        fraction = flown + left > 0 ? flown / (flown + left) : 0
        remaining = left
        if !state.onGround, let speed = state.groundSpeed, speed > 50 {
            estimatedArrival = now.addingTimeInterval(left / speed)
        }
    }

    /// False when the aircraft is too far off the line between the airports to be flying this route.
    public static func isPlausible(_ coordinate: Coordinate, for flight: Flight) -> Bool {
        let detour =
            flight.origin.airport.coordinate.distance(to: coordinate)
            + coordinate.distance(to: flight.destination.airport.coordinate)
        return detour <= flight.distance * 1.35 + 250_000
    }
}
