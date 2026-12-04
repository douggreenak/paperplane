import Foundation

/// The few facts widgets, reminders and Live Activities need about a flight.
public struct GlanceFlight: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var number: String
    public var origin: String
    public var destination: String
    public var originZone: String?
    public var destinationZone: String?
    public var departure: Date
    public var arrival: Date
    public var gate: String?
    public var isCancelled: Bool

    /// Nil without both times.
    public init?(_ flight: Flight) {
        guard let departure = flight.departureTime, let arrival = flight.arrivalTime else { return nil }
        id = flight.id
        number = flight.number
        origin = flight.origin.airport.code
        destination = flight.destination.airport.code
        originZone = flight.origin.airport.timeZoneIdentifier
        destinationZone = flight.destination.airport.timeZoneIdentifier
        self.departure = departure
        self.arrival = arrival
        gate = flight.origin.gate
        isCancelled = flight.status == .cancelled
    }

    public var route: String { "\(origin) → \(destination)" }

    public var departureText: String { Self.time(departure, zone: originZone) }
    public var arrivalText: String { Self.time(arrival, zone: destinationZone) }

    static func time(_ date: Date, zone: String?) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        return date.formatted(style)
    }

    /// The flight in progress, or else the soonest one still to come.
    public static func next(in flights: [GlanceFlight], at now: Date) -> GlanceFlight? {
        flights.filter { !$0.isCancelled && $0.arrival > now }.min { $0.departure < $1.departure }
    }
}

/// The app writes upcoming flights here for its widgets to read.
public enum GlanceStore {
    public static let appGroup = "group.com.douggreenak.paperplane"
    fileprivate static let key = "glanceFlights"

    public static func save(_ flights: [GlanceFlight], to defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) {
        defaults?.set(try? JSONEncoder().encode(flights), forKey: key)
    }

    public static func load(from defaults: UserDefaults? = UserDefaults(suiteName: appGroup)) -> [GlanceFlight] {
        guard let data = defaults?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([GlanceFlight].self, from: data)) ?? []
    }
}

/// The form flights take when the phone sends them to the watch.
extension GlanceStore {
    public static func message(_ flights: [GlanceFlight]) -> [String: Any] {
        [key: (try? JSONEncoder().encode(flights)) ?? Data()]
    }

    /// Nil when the message isn't one of ours.
    public static func data(in message: [String: Any]) -> Data? {
        message[key] as? Data
    }

    public static func flights(from data: Data) -> [GlanceFlight]? {
        try? JSONDecoder().decode([GlanceFlight].self, from: data)
    }
}
