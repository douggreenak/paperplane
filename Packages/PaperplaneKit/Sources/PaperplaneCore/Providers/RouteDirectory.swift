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

/// Looks up where a callsign usually flies, and which airline a code belongs to.
public protocol RouteDirectory: Sendable {
    func route(callsign: String) async throws -> FlightRoute?
    func airlines(code: String) async throws -> [Airline]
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
        var model: Airline { Airline(iata: iata, icao: icao, name: name) }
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

    public func airlines(code: String) async throws -> [Airline] {
        ["PP", "PPL"].contains(code.uppercased()) ? [Airline(iata: "PP", icao: "PPL", name: "Paperplane Air")] : []
    }
}
