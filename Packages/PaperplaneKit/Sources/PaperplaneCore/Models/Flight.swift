import Foundation

public struct Airline: Codable, Hashable, Sendable {
    public var iata: String?
    public var icao: String?
    public var name: String
    public var country: String?
    /// The word spoken on the radio, such as `SPEEDBIRD`.
    public var radioCallsign: String?

    public init(
        iata: String? = nil, icao: String? = nil, name: String, country: String? = nil, radioCallsign: String? = nil
    ) {
        self.iata = iata
        self.icao = icao
        self.name = name
        self.country = country
        self.radioCallsign = radioCallsign
    }
}

public struct Airport: Codable, Hashable, Sendable {
    public var iata: String?
    public var icao: String?
    public var name: String
    public var city: String?
    public var coordinate: Coordinate
    /// IANA identifier, for example `America/Anchorage`.
    public var timeZoneIdentifier: String?
    /// ISO 3166 two letter code.
    public var country: String?
    /// Meters above sea level.
    public var elevation: Double?

    public init(
        iata: String? = nil,
        icao: String? = nil,
        name: String,
        city: String? = nil,
        coordinate: Coordinate,
        timeZoneIdentifier: String? = nil,
        country: String? = nil,
        elevation: Double? = nil
    ) {
        self.iata = iata
        self.icao = icao
        self.name = name
        self.city = city
        self.coordinate = coordinate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.country = country
        self.elevation = elevation
    }
}

public enum FlightStatus: String, Codable, CaseIterable, Sendable {
    case scheduled
    case boarding
    case departed
    case enRoute
    case landed
    case arrived
    case cancelled
    case diverted
    case unknown
}

public struct FlightTimes: Codable, Hashable, Sendable {
    public var scheduled: Date?
    public var estimated: Date?
    public var actual: Date?

    public init(scheduled: Date? = nil, estimated: Date? = nil, actual: Date? = nil) {
        self.scheduled = scheduled
        self.estimated = estimated
        self.actual = actual
    }

    /// The most trustworthy time available.
    public var best: Date? { actual ?? estimated ?? scheduled }

    /// Positive when late. Nil without both a scheduled time and an update.
    public var delay: TimeInterval? {
        guard let scheduled, let current = actual ?? estimated else { return nil }
        return current.timeIntervalSince(scheduled)
    }
}

/// One end of a flight.
public struct FlightEndpoint: Codable, Hashable, Sendable {
    public var airport: Airport
    public var times: FlightTimes
    public var terminal: String?
    public var gate: String?

    public init(airport: Airport, times: FlightTimes = FlightTimes(), terminal: String? = nil, gate: String? = nil) {
        self.airport = airport
        self.times = times
        self.terminal = terminal
        self.gate = gate
    }
}

public struct Flight: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var airline: Airline?
    /// Marketing flight number including airline code, for example `AS65`.
    public var number: String
    public var callsign: String?
    public var origin: FlightEndpoint
    public var destination: FlightEndpoint
    public var status: FlightStatus
    public var aircraft: Aircraft?
    public var baggageClaim: String?
    /// Tail number, when known. Used to find the aircraft before it takes up this flight.
    public var registration: String?
    public var booking: Booking?

    public init(
        id: UUID = UUID(),
        airline: Airline? = nil,
        number: String,
        callsign: String? = nil,
        origin: FlightEndpoint,
        destination: FlightEndpoint,
        status: FlightStatus = .scheduled,
        aircraft: Aircraft? = nil,
        baggageClaim: String? = nil,
        registration: String? = nil,
        booking: Booking? = nil
    ) {
        self.id = id
        self.airline = airline
        self.number = number
        self.callsign = callsign
        self.origin = origin
        self.destination = destination
        self.status = status
        self.aircraft = aircraft
        self.baggageClaim = baggageClaim
        self.registration = registration
        self.booking = booking
    }
}
