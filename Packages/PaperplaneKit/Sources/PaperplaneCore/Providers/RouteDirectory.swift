import Foundation

public struct FlightRoute: Hashable, Sendable {
    public var airline: Airline?
    /// Marketing flight number, such as `BR653`.
    public var flightNumber: String?
    public var origin: Airport
    public var destination: Airport

    public init(airline: Airline? = nil, flightNumber: String? = nil, origin: Airport, destination: Airport) {
        self.airline = airline
        self.flightNumber = flightNumber
        self.origin = origin
        self.destination = destination
    }
}

/// A registry entry for one airframe.
public struct AircraftRecord: Hashable, Sendable {
    public var registration: String?
    public var manufacturer: String?
    public var model: String?
    public var typeCode: String?
    public var owner: String?
    public var country: String?

    /// `Boeing 737-990ER`, or whatever part of that is known.
    public var description: String? {
        let name = [manufacturer, model].compactMap { $0?.nonBlank }.joined(separator: " ")
        return name.nonBlank ?? typeCode?.nonBlank
    }
}

/// Looks up where a callsign usually flies, and which airline a code belongs to.
public protocol RouteDirectory: Sendable {
    func route(callsign: String) async throws -> FlightRoute?
    func airlines(code: String) async throws -> [Airline]
    /// Nil when the airframe isn't in the registry.
    func record(of icao24: ICAO24) async throws -> AircraftRecord?
    /// The address of a registered airframe. Nil when the registry doesn't know the tail number.
    func address(registration: String) async throws -> ICAO24?
}

/// adsbdb.com, a free crowd-sourced database. Routes are typical ones, not today's filed plan.
public actor ADSBDBDirectory: RouteDirectory {
    private let client: HTTPClient
    private let baseURL = URL(string: "https://api.adsbdb.com/v0")!
    private var routes: [String: FlightRoute?] = [:]

    public init(client: HTTPClient? = nil) {
        self.client = client ?? HTTPClient(limiter: RateLimiter(minimumInterval: 0.5), cacheTTL: 3600)
    }

    public func route(callsign: String) async throws -> FlightRoute? {
        let key = Self.identifier(callsign)
        guard !key.isEmpty else { return nil }
        if let known = routes[key] { return known }
        let route: FlightRoute?
        do {
            route = try Self.decodeRoute(try await client.get(baseURL.appending(path: "callsign/\(key)")).body)
        } catch HTTPError.status(404) {
            route = nil
        }
        routes[key] = .some(route)
        return route
    }

    public func airlines(code: String) async throws -> [Airline] {
        let key = Self.identifier(code)
        guard !key.isEmpty else { return [] }
        do {
            return try Self.decodeAirlines(try await client.get(baseURL.appending(path: "airline/\(key)")).body)
        } catch HTTPError.status(404) {
            return []
        }
    }

    public func record(of icao24: ICAO24) async throws -> AircraftRecord? {
        // Non-ICAO addresses aren't registered.
        guard !icao24.value.hasPrefix("~") else { return nil }
        do {
            return try Self.decodeRecord(
                try await client.get(baseURL.appending(path: "aircraft/\(icao24.value)")).body)
        } catch HTTPError.status(404) {
            return nil
        }
    }

    public func address(registration: String) async throws -> ICAO24? {
        let key = registration.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        guard !key.isEmpty else { return nil }
        do {
            return try Self.decodeAddress(try await client.get(baseURL.appending(path: "aircraft/\(key)")).body)
        } catch HTTPError.status(404) {
            return nil
        }
    }

    static func decodeAddress(_ data: Data) throws -> ICAO24? {
        try JSONDecoder().decode(Envelope<RecordBody>.self, from: data).response.aircraft.mode_s.flatMap(ICAO24.init)
    }

    static func decodeRecord(_ data: Data) throws -> AircraftRecord {
        let body = try JSONDecoder().decode(Envelope<RecordBody>.self, from: data).response.aircraft
        return AircraftRecord(
            registration: body.registration?.nonBlank,
            manufacturer: body.manufacturer?.nonBlank,
            model: body.type?.nonBlank,
            typeCode: body.icao_type?.nonBlank,
            owner: body.registered_owner?.nonBlank,
            country: body.registered_owner_country_name?.nonBlank
        )
    }

    private struct RecordBody: Decodable {
        struct Entry: Decodable {
            var mode_s: String?
            var type: String?
            var icao_type: String?
            var manufacturer: String?
            var registration: String?
            var registered_owner: String?
            var registered_owner_country_name: String?
        }
        var aircraft: Entry
    }

    private static func identifier(_ raw: String) -> String {
        raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static func decodeRoute(_ data: Data) throws -> FlightRoute {
        let route = try JSONDecoder().decode(Envelope<RouteBody>.self, from: data).response.flightroute
        return FlightRoute(
            airline: route.airline?.model,
            flightNumber: route.callsign_iata,
            origin: route.origin.model,
            destination: route.destination.model
        )
    }

    static func decodeAirlines(_ data: Data) throws -> [Airline] {
        try JSONDecoder().decode(Envelope<[AirlineBody]>.self, from: data).response.map(\.model)
    }

    private struct Envelope<Body: Decodable>: Decodable {
        var response: Body
    }

    private struct RouteBody: Decodable {
        struct Route: Decodable {
            var callsign_iata: String?
            var airline: AirlineBody?
            var origin: AirportBody
            var destination: AirportBody
        }
        var flightroute: Route
    }

    private struct AirlineBody: Decodable {
        var name: String
        var icao: String?
        var iata: String?
        var country: String?
        var callsign: String?
        var model: Airline {
            Airline(iata: iata, icao: icao, name: name, country: country, radioCallsign: callsign)
        }
    }

    private struct AirportBody: Decodable {
        var name: String
        var iata_code: String?
        var icao_code: String?
        var municipality: String?
        var latitude: Double
        var longitude: Double
        var model: Airport {
            Airport(
                iata: iata_code,
                icao: icao_code,
                name: name,
                city: municipality,
                coordinate: Coordinate(latitude: latitude, longitude: longitude)
            )
        }
    }
}

/// Fixed answers for previews, demo mode and tests.
public struct MockRouteDirectory: RouteDirectory {
    public init() {}

    public func route(callsign: String) async throws -> FlightRoute? {
        FlightRoute(
            airline: Airline(iata: "PP", icao: "PPL", name: "Paperplane Air"),
            flightNumber: "PP" + callsign.drop { !$0.isNumber },
            origin: Airport(
                iata: "ANC", icao: "PANC", name: "Ted Stevens Anchorage International", city: "Anchorage",
                coordinate: Coordinate(latitude: 61.1743, longitude: -149.9962)),
            destination: Airport(
                iata: "SEA", icao: "KSEA", name: "Seattle-Tacoma International", city: "Seattle",
                coordinate: Coordinate(latitude: 47.449, longitude: -122.3093))
        )
    }

    public func record(of icao24: ICAO24) async throws -> AircraftRecord? {
        AircraftRecord(
            registration: "N100PP", manufacturer: "Boeing", model: "737-800", typeCode: "B738",
            owner: "Paperplane Air", country: "United States")
    }

    public func address(registration: String) async throws -> ICAO24? {
        registration.uppercased() == "N100PP" ? ICAO24("f00064") : nil
    }

    public func airlines(code: String) async throws -> [Airline] {
        ["PP", "PPL"].contains(code.uppercased()) ? [Airline(iata: "PP", icao: "PPL", name: "Paperplane Air")] : []
    }
}
