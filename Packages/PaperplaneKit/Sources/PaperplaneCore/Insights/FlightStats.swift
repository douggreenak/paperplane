import Foundation

/// Totals over flights already flown. Cancelled and future flights are not counted.
public struct FlightStats: Sendable {
    public struct Count: Hashable, Sendable, Identifiable {
        public var name: String
        public var count: Int
        public var id: String { name }
    }

    public var flights: [Flight]
    /// Great-circle meters.
    public var distance: Double
    public var airTime: TimeInterval
    public var airports: [Count]
    public var airlines: [Count]
    public var routes: [Count]
    /// ISO country codes.
    public var countries: [String]
    public var aircraft: Int
    public var longest: Flight?
    public var shortest: Flight?
    /// Flights per month, January first.
    public var monthly: [Int]

    /// Rough kilograms of CO₂ for one economy seat: about 115 g per passenger kilometer.
    public var carbonKilograms: Double { distance / 1000 * 0.115 }

    public static func isFlown(_ flight: Flight, at now: Date) -> Bool {
        flight.status != .cancelled && flight.arrivalTime.map { $0 <= now } == true
    }

    /// The calendar year of departure on the origin airport's clocks.
    public static func year(of flight: Flight) -> Int? {
        flight.departureTime.map { components(of: $0, at: flight.origin.airport).year! }
    }

    private static func components(of date: Date, at airport: Airport) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = airport.timeZone ?? WallClock.utc
        return calendar.dateComponents([.year, .month], from: date)
    }

    public init(_ all: [Flight], year: Int? = nil, now: Date = .now, database: AirportDatabase = .bundled) {
        flights = all.filter { Self.isFlown($0, at: now) && (year == nil || Self.year(of: $0) == year) }
        distance = flights.reduce(0) { $0 + $1.distance }
        airTime = flights.reduce(0) { $0 + ($1.duration ?? 0) }
        airports = Self.tally(flights.flatMap { [$0.origin.airport.code, $0.destination.airport.code] })
        airlines = Self.tally(flights.compactMap(Self.airlineName))
        // A route counts the same in either direction.
        routes = Self.tally(
            flights.map { [$0.origin.airport.code, $0.destination.airport.code].sorted().joined(separator: " – ") })
        countries = Set(
            flights.flatMap { [$0.origin.airport, $0.destination.airport] }
                .compactMap { $0.country ?? database.airport(code: $0.code)?.country }
        ).sorted()
        aircraft = Set(flights.compactMap(\.registration)).count
        longest = flights.max { $0.distance < $1.distance }
        shortest = flights.min { $0.distance < $1.distance }
        var monthly = [Int](repeating: 0, count: 12)
        for flight in flights {
            if let date = flight.departureTime {
                monthly[Self.components(of: date, at: flight.origin.airport).month! - 1] += 1
            }
        }
        self.monthly = monthly
    }

    private static func airlineName(_ flight: Flight) -> String? {
        flight.airline?.name ?? SearchTerm(flight.number).iataFlight?.airline
    }

    /// Most frequent first.
    private static func tally(_ names: [String]) -> [Count] {
        Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
            .map { Count(name: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    /// Years that have flown flights, newest first.
    public static func years(_ all: [Flight], now: Date = .now) -> [Int] {
        Set(all.filter { isFlown($0, at: now) }.compactMap(year(of:))).sorted(by: >)
    }
}
