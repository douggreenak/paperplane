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
        /// The updated times put arrival before departure.
        case updatedTimesOutOfOrder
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
    public var seat = ""
    public var confirmationCode = ""
    public var cabin: CabinClass?
    /// Comma separated.
    public var tags = ""
    /// A changed departure the airline has announced, as a wall time.
    public var departureEstimatedWall: Date?
    public var departureActualWall: Date?
    public var arrivalEstimatedWall: Date?
    public var arrivalActualWall: Date?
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
        seat = flight.booking?.seat ?? ""
        confirmationCode = flight.booking?.confirmationCode ?? ""
        cabin = flight.booking?.cabin
        tags = flight.booking?.tags?.joined(separator: ", ") ?? ""
        func wall(_ time: Date?, _ airport: Airport) -> Date? {
            guard let time, let zone = airport.timeZone else { return nil }
            return WallClock.wall(from: time, in: zone)
        }
        departureEstimatedWall = wall(flight.origin.times.estimated, flight.origin.airport)
        departureActualWall = wall(flight.origin.times.actual, flight.origin.airport)
        arrivalEstimatedWall = wall(flight.destination.times.estimated, flight.destination.airport)
        arrivalActualWall = wall(flight.destination.times.actual, flight.destination.airport)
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

    private func updated(_ wall: Date?, at airport: Airport?) -> Date? {
        guard let wall, let zone = airport?.timeZone else { return nil }
        return WallClock.instant(fromWall: wall, in: zone)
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
        if let instants {
            let leaves =
                updated(departureActualWall, at: origin) ?? updated(departureEstimatedWall, at: origin)
                ?? instants.departure
            let lands =
                updated(arrivalActualWall, at: destination) ?? updated(arrivalEstimatedWall, at: destination)
                ?? instants.arrival
            // A late departure often arrives "before it left" until the arrival is updated too, so only
            // times the user has actually given are compared.
            let arrivalGiven = arrivalActualWall != nil || arrivalEstimatedWall != nil
            if arrivalGiven && lands <= leaves { problems.append(.updatedTimesOutOfOrder) }
        }
        return problems
    }

    /// Nil while there are problems. Editing keeps the flight's id.
    public func makeFlight() -> Flight? {
        guard problems.isEmpty, let origin, let destination, let instants else { return nil }
        // Changing the number makes the stored callsign stale.
        let keepsCallsign = original.map { $0.number == normalizedNumber } ?? true
        let departure = FlightTimes(
            scheduled: instants.departure, estimated: updated(departureEstimatedWall, at: origin),
            actual: updated(departureActualWall, at: origin))
        let arrival = FlightTimes(
            scheduled: instants.arrival, estimated: updated(arrivalEstimatedWall, at: destination),
            actual: updated(arrivalActualWall, at: destination))
        let booking = Booking(
            seat: seat.nonBlank?.uppercased(), confirmationCode: confirmationCode.nonBlank?.uppercased(), cabin: cabin,
            tags: Booking.tags(from: tags))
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
            registration: registration.uppercased().nonBlank,
            booking: booking.isEmpty ? nil : booking
        )
    }
}
