import Foundation

/// A change of planes between two followed flights.
public struct Connection: Hashable, Sendable {
    public enum Risk: String, Sendable {
        /// The next flight leaves before this one arrives.
        case missed
        case tight
        case comfortable
    }

    public var inbound: Flight
    public var outbound: Flight
    /// Seconds between the best known arrival and departure. Negative when they overlap.
    public var layover: TimeInterval
    public var isInternational: Bool
    public var changesTerminal: Bool

    public var airport: Airport { inbound.destination.airport }

    /// A rule of thumb, not any airline's or airport's published minimum.
    public var suggestedMinimum: TimeInterval {
        let base = isInternational ? 75 : 45
        return TimeInterval((base + (changesTerminal ? 15 : 0)) * 60)
    }

    public var risk: Risk {
        if layover <= 0 { return .missed }
        return layover < suggestedMinimum ? .tight : .comfortable
    }

    /// Longer than this and it's a visit rather than a connection.
    static let longest: TimeInterval = 24 * 3600

    init?(from inbound: Flight, to outbound: Flight) {
        // Detected on the scheduled times, so that a long delay doesn't hide the connection it breaks.
        guard inbound.id != outbound.id, inbound.status != .cancelled, outbound.status != .cancelled,
            inbound.destination.airport.code == outbound.origin.airport.code,
            let planned = Self.gap(
                inbound.destination.times.scheduled ?? inbound.arrivalTime,
                outbound.origin.times.scheduled ?? outbound.departureTime),
            (0...Self.longest).contains(planned),
            let layover = Self.gap(inbound.arrivalTime, outbound.departureTime)
        else { return nil }
        self.inbound = inbound
        self.outbound = outbound
        self.layover = layover
        let here = inbound.destination.airport.country
        isInternational = [inbound.origin.airport.country, outbound.destination.airport.country]
            .contains { country in country != nil && here != nil && country != here }
        let from = inbound.destination.terminal
        let to = outbound.origin.terminal
        changesTerminal = from != nil && to != nil && from?.caseInsensitiveCompare(to ?? "") != .orderedSame
    }

    private static func gap(_ from: Date?, _ to: Date?) -> TimeInterval? {
        guard let from, let to else { return nil }
        return to.timeIntervalSince(from)
    }

    /// Each flight paired with the first departure from where it lands.
    public static func find(in flights: [Flight]) -> [Connection] {
        let ordered = flights.sorted { ($0.departureTime ?? .distantPast) < ($1.departureTime ?? .distantPast) }
        return ordered.compactMap { inbound in
            ordered.lazy.compactMap { Connection(from: inbound, to: $0) }
                .min { $0.outbound.departureTime ?? .distantFuture < $1.outbound.departureTime ?? .distantFuture }
        }
    }
}
