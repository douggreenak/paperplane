import Foundation

extension FlightRoute {
    /// Where a position lies against the great circle from the origin to the destination.
    public struct Fit: Hashable, Sendable {
        /// Meters off the line. Always positive.
        public var offLine: Double
        /// Meters from the origin along the line, negative before it and beyond the total after the destination.
        public var along: Double
        /// Length of the whole route in meters.
        public var total: Double
    }

    public func fit(of position: Coordinate) -> Fit {
        let radius = Coordinate.earthRadiusMeters
        let total = origin.coordinate.distance(to: destination.coordinate)
        let angular = origin.coordinate.distance(to: position) / radius
        let toPosition = origin.coordinate.bearing(to: position).radians
        let toDestination = origin.coordinate.bearing(to: destination.coordinate).radians
        let cross = asin(max(-1, min(1, sin(angular) * sin(toPosition - toDestination))))
        let alongAngle = acos(max(-1, min(1, cos(angular) / max(cos(cross), 1e-9))))
        let sign: Double = cos(toPosition - toDestination) >= 0 ? 1 : -1
        return Fit(offLine: abs(cross) * radius, along: sign * alongAngle * radius, total: total)
    }

    /// Whether an aircraft here could be flying this route. Routes come from a crowd-sourced list by callsign, and a
    /// flight number that serves several legs has only one of them listed, so this catches the wrong leg.
    public func isPlausible(for position: Coordinate) -> Bool {
        let fit = fit(of: position)
        let slack = max(100_000, fit.total * 0.2)
        return fit.offLine <= slack && fit.along >= -50_000 && fit.along <= fit.total + 50_000
    }
}

extension ScheduleDatabase {
    /// The leg of a flight number that an aircraft at this position is on, from the usual schedules.
    public func leg(
        of designator: String, at position: Coordinate, airports: AirportDatabase = .bundled
    ) -> FlightRoute? {
        let letters = designator.uppercased().filter { !$0.isWhitespace }
        guard let split = letters.firstIndex(where: \.isNumber), split > letters.startIndex,
            let number = Int(letters[split...])
        else { return nil }
        let carrier = String(letters[..<split])
        var best: (route: FlightRoute, offLine: Double)?
        for flight in flights(carrier: carrier, number: number) {
            guard let from = airports.airport(code: flight.origin), let to = airports.airport(code: flight.destination)
            else { continue }
            let route = FlightRoute(flightNumber: flight.designator, origin: from, destination: to)
            guard route.isPlausible(for: position) else { continue }
            let offLine = route.fit(of: position).offLine
            if best.map({ offLine < $0.offLine }) ?? true { best = (route, offLine) }
        }
        return best?.route
    }
}
