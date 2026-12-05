import Foundation

/// A flight added in one go, as from Shortcuts. Times are wall times at each airport (see `WallClock`).
public struct QuickFlight: Sendable {
    public enum Failure: Error, Equatable {
        case unknownAirport(String)
        case invalid([FlightDraft.Problem])
    }

    public var number: String
    public var origin: String
    public var destination: String
    public var departureWall: Date
    /// Estimated from the distance when not given.
    public var arrivalWall: Date?

    public init(number: String, origin: String, destination: String, departureWall: Date, arrivalWall: Date? = nil) {
        self.number = number
        self.origin = origin
        self.destination = destination
        self.departureWall = departureWall
        self.arrivalWall = arrivalWall
    }

    /// Meters per second over the whole trip, and the time spent taxiing and climbing.
    private static let cruise = 800_000.0 / 3600
    private static let ground: TimeInterval = 30 * 60

    public func flight(airports: AirportDatabase = .bundled) throws -> Flight {
        func airport(_ code: String) throws -> Airport {
            let trimmed = code.trimmingCharacters(in: .whitespaces).uppercased()
            guard let found = airports.airport(code: trimmed) else { throw Failure.unknownAirport(code) }
            return found
        }
        let from = try airport(origin)
        let to = try airport(destination)
        var draft = FlightDraft()
        draft.number = number
        draft.origin = from
        draft.destination = to
        draft.departureWall = departureWall
        if let arrivalWall {
            draft.arrivalWall = arrivalWall
        } else if let departureZone = from.timeZone, let arrivalZone = to.timeZone {
            let duration = from.coordinate.distance(to: to.coordinate) / Self.cruise + Self.ground
            let arrival = WallClock.instant(fromWall: departureWall, in: departureZone).addingTimeInterval(
                (duration / 300).rounded() * 300)
            draft.arrivalWall = WallClock.wall(from: arrival, in: arrivalZone)
        }
        guard let flight = draft.makeFlight() else { throw Failure.invalid(draft.problems) }
        return flight
    }
}

/// Spoken and written answers about stored flights.
public enum FlightAnswers {
    public static func upcoming(_ flights: [GlanceFlight], at now: Date) -> [GlanceFlight] {
        flights.filter { !$0.isCancelled && $0.arrival > now }.sorted { $0.departure < $1.departure }
    }

    public static func list(_ flights: [GlanceFlight], at now: Date, limit: Int = 3) -> String {
        let coming = upcoming(flights, at: now)
        guard !coming.isEmpty else { return "You have no upcoming flights in Paperplane." }
        let lines = coming.prefix(limit).map { "\($0.number), \($0.origin) to \($0.destination), \(day($0))" }
        let more = coming.count > limit ? " And \(coming.count - limit) more." : ""
        return "You have \(coming.count) upcoming. " + lines.joined(separator: ". ") + "." + more
    }

    /// Only what the entered times say; nothing here is confirmed by the airline.
    public static func status(_ flight: GlanceFlight, at now: Date) -> String {
        var parts = [
            "\(flight.number), \(flight.origin) to \(flight.destination): \(flight.phase(at: now).lowercased())"
        ]
        if !flight.isCancelled {
            if now < flight.departure {
                parts.append("departs \(day(flight))")
                if let gate = flight.gate { parts.append("gate \(gate)") }
            } else if now < flight.arrival {
                parts.append("due at \(flight.arrivalText)")
            }
            if let delay = flight.delayText { parts.append(delay) }
        }
        return parts.joined(separator: ", ") + ". Based on the times you entered."
    }

    /// The date and time where the flight leaves from.
    private static func day(_ flight: GlanceFlight) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.wide).month().day()
        style.timeZone = flight.originZone.flatMap(TimeZone.init(identifier:)) ?? .current
        return "\(flight.departure.formatted(style)) at \(flight.departureText)"
    }
}
