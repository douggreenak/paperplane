import Foundation

/// A flight found in a boarding pass, calendar or file, before it has been checked and saved.
public struct ImportCandidate: Hashable, Sendable, Identifiable {
    public enum Moment: Hashable, Sendable {
        /// An exact point in time.
        case instant(Date)
        /// A reading of the airport's clocks, as a wall time (see `WallClock`).
        case wall(Date)
    }

    public var id = UUID()
    public var number: String
    public var originCode: String
    public var destinationCode: String
    /// The departure day, as a wall time, when no time of day is known.
    public var day: Date?
    public var departure: Moment?
    public var arrival: Moment?
    public var registration: String?
    public var notes: String
    public var booking: Booking?
    public var departureTerminal: String?
    public var departureGate: String?
    public var arrivalTerminal: String?
    public var arrivalGate: String?
    public var actualDeparture: Moment?
    public var actualArrival: Moment?
    public var isCancelled = false

    public init(
        number: String, originCode: String, destinationCode: String, day: Date? = nil, departure: Moment? = nil,
        arrival: Moment? = nil, registration: String? = nil, notes: String = ""
    ) {
        self.number = number
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.day = day
        self.departure = departure
        self.arrival = arrival
        self.registration = registration
        self.notes = notes
    }

    /// Cruise at about 220 m/s plus taxi, climb and descent.
    static func typicalDuration(distance: Double) -> TimeInterval {
        (distance / 220 + 30 * 60).rounded()
    }

    /// A draft ready for saving or editing. `timesAreGuessed` is true when the source lacked either time.
    public func draft(using airports: AirportDatabase) -> (draft: FlightDraft, timesAreGuessed: Bool) {
        var draft = FlightDraft()
        draft.number = number
        draft.origin = airports.airport(code: originCode)
        draft.destination = airports.airport(code: destinationCode)
        draft.registration = registration ?? ""
        draft.seat = booking?.seat ?? ""
        draft.confirmationCode = booking?.confirmationCode ?? ""
        draft.cabin = booking?.cabin
        draft.tags = booking?.tags?.joined(separator: ", ") ?? ""
        draft.departureTerminal = departureTerminal ?? ""
        draft.departureGate = departureGate ?? ""
        draft.arrivalTerminal = arrivalTerminal ?? ""
        draft.arrivalGate = arrivalGate ?? ""
        draft.isCancelled = isCancelled

        func wall(_ moment: Moment, at airport: Airport?) -> Date {
            switch moment {
            case .wall(let date): date
            case .instant(let date): WallClock.wall(from: date, in: airport?.timeZone ?? WallClock.utc)
            }
        }
        var guessed = false
        if let departure {
            draft.departureWall = wall(departure, at: draft.origin)
        } else {
            guessed = true
            // Noon on the known day.
            if let day {
                draft.departureWall = Date(
                    timeIntervalSince1970: (day.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400 + 43_200)
            }
        }
        if let arrival {
            draft.arrivalWall = wall(arrival, at: draft.destination)
        } else {
            guessed = true
            if let origin = draft.origin, let destination = draft.destination, let from = origin.timeZone,
                let to = destination.timeZone
            {
                let leaves = WallClock.instant(fromWall: draft.departureWall, in: from)
                let duration = Self.typicalDuration(distance: origin.coordinate.distance(to: destination.coordinate))
                draft.arrivalWall = WallClock.wall(from: leaves.addingTimeInterval(duration), in: to)
            } else {
                draft.arrivalWall = draft.departureWall.addingTimeInterval(2 * 3600)
            }
        }
        draft.departureActualWall = actualDeparture.map { wall($0, at: draft.origin) }
        draft.arrivalActualWall = actualArrival.map { wall($0, at: draft.destination) }
        return (draft, guessed)
    }

    /// True when `flight` is probably the same booking: same number and origin, departing within a day.
    public func duplicates(_ flight: Flight, using airports: AirportDatabase) -> Bool {
        guard let mine = draft(using: airports).draft.makeFlight(), let a = mine.departureTime,
            let b = flight.departureTime
        else { return false }
        return mine.number == flight.number && mine.origin.airport.code == flight.origin.airport.code
            && abs(a.timeIntervalSince(b)) < 20 * 3600
    }
}
