import Foundation

/// A flight being typed in or edited. Times are wall times at the respective airport (see `WallClock`).
public struct FlightDraft: Sendable {
    public enum Problem: Hashable, Sendable {
        case missingNumber
        case missingOrigin
        case missingDestination
        case sameAirport
        case missingTimeZone(Airport)
        case arrivalNotAfterDeparture
        case tooLong
    }

    public var number = ""
    public var callsign: String?
    public var airline: Airline?
    public var origin: Airport?
    public var destination: Airport?
    public var departureWall: Date
    public var arrivalWall: Date
    public var registration = ""
    public var departureTerminal = ""
    public var departureGate = ""
    public var arrivalTerminal = ""
    public var arrivalGate = ""
    public var baggageClaim = ""
    public var isCancelled = false
    private var original: Flight?

    public init(now: Date = .now) {
        let hour = (now.timeIntervalSince1970 / 3600).rounded(.up) * 3600
        departureWall = Date(timeIntervalSince1970: hour + 86_400)
        arrivalWall = departureWall.addingTimeInterval(2 * 3600)
    }

    public init(editing flight: Flight) {
        self.init()
        original = flight
        number = flight.number
        callsign = flight.callsign
        airline = flight.airline
        origin = flight.origin.airport
        destination = flight.destination.airport
        if let time = flight.origin.times.scheduled, let zone = flight.origin.airport.timeZone {
            departureWall = WallClock.wall(from: time, in: zone)
        }
        if let time = flight.destination.times.scheduled, let zone = flight.destination.airport.timeZone {
            arrivalWall = WallClock.wall(from: time, in: zone)
        }
        registration = flight.registration ?? ""
        departureTerminal = flight.origin.terminal ?? ""
        departureGate = flight.origin.gate ?? ""
        arrivalTerminal = flight.destination.terminal ?? ""
        arrivalGate = flight.destination.gate ?? ""
        baggageClaim = flight.baggageClaim ?? ""
        isCancelled = flight.status == .cancelled
    }

    public var normalizedNumber: String {
        number.uppercased().filter { !$0.isWhitespace }
    }

    private var instants: (departure: Date, arrival: Date)? {
        guard let from = origin?.timeZone, let to = destination?.timeZone else { return nil }
        return (
            WallClock.instant(fromWall: departureWall, in: from),
            WallClock.instant(fromWall: arrivalWall, in: to)
        )
    }

    /// Nil until both airports have time zones.
    public var duration: TimeInterval? {
        instants.map { $0.arrival.timeIntervalSince($0.departure) }
    }

    public var problems: [Problem] {
        var problems: [Problem] = []
        if normalizedNumber.isEmpty { problems.append(.missingNumber) }
        if origin == nil { problems.append(.missingOrigin) }
        if destination == nil { problems.append(.missingDestination) }
        if let origin, let destination, origin.coordinate == destination.coordinate { problems.append(.sameAirport) }
        for airport in [origin, destination].compactMap({ $0 }) where airport.timeZone == nil {
            problems.append(.missingTimeZone(airport))
        }
        if let duration {
            if duration <= 0 { problems.append(.arrivalNotAfterDeparture) }
            if duration > 24 * 3600 { problems.append(.tooLong) }
        }
        return problems
    }

    /// Nil while there are problems. Editing keeps the flight's id.
    public func makeFlight() -> Flight? {
        guard problems.isEmpty, let origin, let destination, let instants else { return nil }
        // Changing the number makes the stored callsign stale.
        let keepsCallsign = original.map { $0.number == normalizedNumber } ?? true
        var departure = original?.origin.times ?? FlightTimes()
        departure.scheduled = instants.departure
        var arrival = original?.destination.times ?? FlightTimes()
        arrival.scheduled = instants.arrival
        let previousStatus = original?.status ?? .scheduled
        return Flight(
            id: original?.id ?? UUID(),
            airline: keepsCallsign ? airline : nil,
            number: normalizedNumber,
            callsign: keepsCallsign ? callsign : nil,
            origin: FlightEndpoint(
                airport: origin, times: departure, terminal: departureTerminal.nonBlank, gate: departureGate.nonBlank),
            destination: FlightEndpoint(
                airport: destination, times: arrival, terminal: arrivalTerminal.nonBlank, gate: arrivalGate.nonBlank),
            status: isCancelled ? .cancelled : (previousStatus == .cancelled ? .scheduled : previousStatus),
            aircraft: original?.aircraft,
            baggageClaim: baggageClaim.nonBlank,
            registration: registration.uppercased().nonBlank
        )
    }
}
