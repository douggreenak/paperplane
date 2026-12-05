import Foundation

/// The user's own record with one airline.
public struct AirlineHistory: Sendable {
    /// Flights already flown, newest first.
    public var flights: [Flight]
    /// Great-circle meters.
    public var distance: Double
    /// Flights with an actual or revised arrival time recorded beside the scheduled one.
    public var timed: Int
    /// How many of those arrived less than 15 minutes late.
    public var onTime: Int
    /// Mean of how late the timed flights arrived, counting early ones as negative. Nil when none were timed.
    public var averageDelay: TimeInterval?

    public static let lateAfter: TimeInterval = 15 * 60

    public init(_ all: [Flight], airline: Airline, now: Date = .now) {
        flights = all.filter { Self.matches($0, airline: airline) && FlightStats.isFlown($0, at: now) }
            .sorted { ($0.departureTime ?? .distantPast) > ($1.departureTime ?? .distantPast) }
        distance = flights.reduce(0) { $0 + $1.distance }
        let delays = flights.compactMap(\.destination.times.delay)
        timed = delays.count
        onTime = delays.filter { $0 < Self.lateAfter }.count
        averageDelay = delays.isEmpty ? nil : delays.reduce(0, +) / Double(delays.count)
    }

    /// By ICAO code where the flight records one, otherwise by the IATA code leading its flight number.
    public static func matches(_ flight: Flight, airline: Airline) -> Bool {
        if let icao = flight.airline?.icao { return icao == airline.icao }
        guard let iata = airline.iata else { return false }
        return (flight.airline?.iata ?? SearchTerm(flight.number).iataFlight?.airline) == iata
    }
}
