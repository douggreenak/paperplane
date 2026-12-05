import Foundation

/// A search for the aircraft flying between two airports. Free feeds don't say where aircraft are going, so the
/// aircraft that look as if they could be on the route are looked up one by one.
public struct RouteSearch: Hashable, Sendable {
    public var origin: Airport
    public var destination: Airport

    /// Most route lookups made for one search.
    public static let lookupLimit = 30

    public init(origin: Airport, destination: Airport) {
        self.origin = origin
        self.destination = destination
    }

    /// Reads `ANC-SEA`, `ANC → SEA`, `PANC/KSEA` or `anc to sea`. Nil unless both airports are known.
    public init?(_ text: String, airports: AirportDatabase = .bundled) {
        let upper = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard let match = upper.wholeMatch(of: /([A-Z]{3,4}) *(?:-|–|—|→|>|\/| TO ) *([A-Z]{3,4})/),
            let origin = airports.airport(code: String(match.1)),
            let destination = airports.airport(code: String(match.2)), origin != destination
        else { return nil }
        self.init(origin: origin, destination: destination)
    }

    public var title: String { "\(origin.code) → \(destination.code)" }

    /// The area to ask the feeds about.
    public var region: BoundingBox {
        let route = RouteRegion(from: origin.coordinate, to: destination.coordinate)
        return BoundingBox(center: route.center, latitudeSpan: route.latitudeSpan, longitudeSpan: route.longitudeSpan)
    }

    /// Airborne airline flights near the great circle and heading the right way. Those clear of both airports come
    /// first, because local traffic crowds the ends.
    public func candidates(in states: [AircraftState]) -> [AircraftState] {
        let direct = origin.coordinate.distance(to: destination.coordinate)
        func detour(_ state: AircraftState) -> Double {
            origin.coordinate.distance(to: state.coordinate) + state.coordinate.distance(to: destination.coordinate)
                - direct
        }
        func nearAnEnd(_ state: AircraftState) -> Bool {
            [origin, destination].contains { $0.coordinate.distance(to: state.coordinate) < 80_000 }
        }
        return states.filter { state in
            // Private aircraft fly under their registration and have no published route.
            guard !state.onGround, let callsign = state.callsign,
                SearchTerm.airlineDesignator(inCallsign: callsign) != nil, detour(state) <= direct * 0.08 + 100_000
            else { return false }
            // Close to either end, aircraft turn every which way.
            guard !nearAnEnd(state), let track = state.track else { return true }
            let off = abs(track - state.coordinate.bearing(to: destination.coordinate))
            return min(off, 360 - off) <= 45
        }
        .sorted { (nearAnEnd($0) ? 1 : 0, detour($0)) < (nearAnEnd($1) ? 1 : 0, detour($1)) }
    }

    public func matches(_ route: FlightRoute) -> Bool {
        func same(_ a: Airport, _ b: Airport) -> Bool {
            (a.iata != nil && a.iata == b.iata) || (a.icao != nil && a.icao == b.icao)
        }
        return same(route.origin, origin) && same(route.destination, destination)
    }
}
