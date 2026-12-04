import Foundation

public enum FlightCategory: String, Sendable {
    case vfr = "VFR"
    case mvfr = "MVFR"
    case ifr = "IFR"
    case lifr = "LIFR"
}

public struct CloudLayer: Hashable, Sendable {
    /// FEW, SCT, BKN, OVC and similar.
    public var cover: String
    /// Meters above the airport.
    public var base: Double?
}

public struct Wind: Hashable, Sendable {
    /// Degrees true. Nil when variable.
    public var direction: Int?
    /// Meters per second.
    public var speed: Double
    public var gust: Double?

    public init(direction: Int?, speed: Double, gust: Double?) {
        self.direction = direction
        self.speed = speed
        self.gust = gust
    }
}

/// A current observation.
public struct Metar: Hashable, Sendable {
    public var observed: Date
    public var raw: String
    /// Celsius.
    public var temperature: Double?
    public var dewPoint: Double?
    public var wind: Wind?
    /// Statute miles, as reported: `10+`, `1.5`.
    public var visibility: String?
    /// Hectopascals.
    public var pressure: Double?
    public var clouds: [CloudLayer]
    public var category: FlightCategory?
}

public struct ForecastPeriod: Hashable, Sendable {
    public var from: Date
    public var to: Date
    /// FM, BECMG, TEMPO or PROB. Nil for the first period.
    public var change: String?
    public var probability: Int?
    public var wind: Wind?
    public var visibility: String?
    public var weather: String?
    public var clouds: [CloudLayer]
}

/// A terminal forecast.
public struct Taf: Hashable, Sendable {
    public var issued: Date?
    public var raw: String
    public var periods: [ForecastPeriod]
}

/// An FAA air traffic management notice about one airport.
public struct AirportNotice: Hashable, Sendable {
    public enum Kind: String, Sendable {
        case groundStop, groundDelay, delay, closure, other
    }

    public var airport: String
    public var kind: Kind
    /// The FAA's heading for this group.
    public var title: String
    /// Label and value pairs in the order the FAA sends them.
    public var details: [Detail]

    public struct Detail: Hashable, Sendable {
        public var label: String
        public var value: String
    }
}

public protocol AirportInfoSource: Sendable {
    /// Nil when the station doesn't report.
    func metar(icao: String) async throws -> Metar?
    func taf(icao: String) async throws -> Taf?
    /// Current notices for a US airport. Empty means none are published.
    func notices(iata: String) async throws -> [AirportNotice]
}
