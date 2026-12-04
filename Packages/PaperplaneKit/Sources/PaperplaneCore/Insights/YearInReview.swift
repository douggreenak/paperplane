import Foundation

/// What made one year of flying different from the others.
public struct YearInReview: Sendable {
    public var year: Int
    public var stats: FlightStats
    /// Nil when nothing was flown the year before.
    public var previous: FlightStats?
    /// Airport codes first visited this year.
    public var newAirports: [String]
    /// Country codes first visited this year.
    public var newCountries: [String]
    /// 1 to 12. The earliest month when several tie.
    public var busiestMonth: Int?

    /// Distance flown as a multiple of the Earth's equator.
    public var timesAroundEarth: Double { stats.distance / 40_075_017 }

    /// Nil when nothing was flown that year.
    public init?(_ flights: [Flight], year: Int, now: Date = .now, database: AirportDatabase = .bundled) {
        let stats = FlightStats(flights, year: year, now: now, database: database)
        guard !stats.flights.isEmpty else { return nil }
        self.year = year
        self.stats = stats
        let last = FlightStats(flights, year: year - 1, now: now, database: database)
        previous = last.flights.isEmpty ? nil : last
        let before = FlightStats(
            flights.filter { FlightStats.year(of: $0).map { $0 < year } == true }, now: now, database: database)
        newAirports = Set(stats.airports.map(\.name)).subtracting(before.airports.map(\.name)).sorted()
        newCountries = Set(stats.countries).subtracting(before.countries).sorted()
        let most = stats.monthly.max() ?? 0
        busiestMonth = most > 0 ? stats.monthly.firstIndex(of: most).map { $0 + 1 } : nil
    }
}
