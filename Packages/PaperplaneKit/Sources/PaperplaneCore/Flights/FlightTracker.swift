import Foundation

/// Where the aircraft assigned to an upcoming flight is.
public enum InboundStatus: Hashable, Sendable {
    case atOrigin(AircraftState)
    /// Flying a callsign whose usual route ends at this flight's origin.
    case inbound(AircraftState, from: Airport, distance: Double, estimatedArrival: Date?)
    /// Seen, but not obviously on its way. `distance` is to the origin airport.
    case elsewhere(AircraftState, distance: Double)
    case notSeen
}

/// Connects a followed flight to live aircraft. Free feeds have no flight assignments, so this matches on
/// callsign and registration.
public struct FlightTracker: Sendable {
    private let provider: any FlightDataProvider
    private let directory: any RouteDirectory

    public init(provider: any FlightDataProvider, directory: any RouteDirectory) {
        self.provider = provider
        self.directory = directory
    }

    /// Radio callsigns this flight number is likely to use. Airlines don't always follow the pattern.
    public func callsigns(forFlightNumber number: String) async throws -> [String] {
        let term = SearchTerm(number)
        if let flight = term.iataFlight {
            return try await directory.airlines(code: flight.airline).compactMap(\.icao).map { $0 + flight.number }
        }
        return term.directQueries.compactMap {
            if case .callsign(let value) = $0 { value } else { nil }
        }
    }

    /// The usual route for a flight number, with the callsign that matched.
    public func route(forFlightNumber number: String) async throws -> (callsign: String, route: FlightRoute)? {
        for callsign in try await callsigns(forFlightNumber: number) {
            if let route = try await directory.route(callsign: callsign) { return (callsign, route) }
        }
        return nil
    }

    /// What the registry says about a tail number. Nil when it doesn't know it.
    public func registryEntry(registration: String) async throws -> AircraftRecord? {
        guard let address = try await directory.address(registration: registration) else { return nil }
        return try await directory.record(of: address)
    }

    /// The aircraft flying this flight now, or nil when none is being received.
    public func aircraft(for flight: Flight) async throws -> AircraftState? {
        var queries: [AircraftQuery] = []
        if let callsign = flight.callsign {
            queries.append(.callsign(callsign))
        } else {
            queries += try await callsigns(forFlightNumber: flight.number).map(AircraftQuery.callsign)
        }
        if let registration = flight.registration { queries.append(.registration(registration)) }
        for query in queries {
            let match = try await provider.search(query).first {
                FlightProgress.isPlausible($0.coordinate, for: flight)
            }
            if let match { return match }
        }
        return nil
    }

    public func inbound(for flight: Flight, now: Date) async throws -> InboundStatus {
        guard let registration = flight.registration,
            let state = try await provider.search(.registration(registration)).first
        else { return .notSeen }
        let origin = flight.origin.airport
        let distance = state.coordinate.distance(to: origin.coordinate)
        if state.onGround {
            return distance < 8_000 ? .atOrigin(state) : .elsewhere(state, distance: distance)
        }
        if let callsign = state.callsign, let route = try? await directory.route(callsign: callsign),
            route.destination.coordinate.distance(to: origin.coordinate) < 8_000
        {
            let speed = state.groundSpeed ?? 0
            return .inbound(
                state,
                from: route.origin,
                distance: distance,
                estimatedArrival: speed > 50 ? now.addingTimeInterval(distance / speed) : nil
            )
        }
        return .elsewhere(state, distance: distance)
    }
}
