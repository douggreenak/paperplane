import Foundation

/// One flight number on one route, as it usually ran.
public struct ScheduledFlight: Hashable, Sendable, Identifiable {
    public var carrier: String
    public var number: Int
    public var origin: String
    public var destination: String
    /// Minutes after midnight on the origin's clock.
    public var departureMinute: Int
    /// Scheduled time from leaving the gate to reaching the other gate.
    public var minutes: Int
    /// ISO weekdays it ran on, 1 for Monday to 7 for Sunday.
    public var weekdays: Set<Int>
    /// How many times it ran in the period the table covers.
    public var times: Int

    public var id: String { "\(carrier)\(number) \(origin)\(destination)" }
    public var designator: String { "\(carrier)\(number)" }

    public func runs(onWeekday weekday: Int) -> Bool { weekdays.contains(weekday) }

    /// The departure and arrival instants for a calendar day at the origin, whose time zone is given.
    public func instants(year: Int, month: Int, day: Int, originZone: TimeZone) -> (departure: Date, arrival: Date)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = originZone
        let parts = DateComponents(
            year: year, month: month, day: day, hour: departureMinute / 60, minute: departureMinute % 60)
        guard let departure = calendar.date(from: parts) else { return nil }
        return (departure, departure.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    /// `Mon to Fri`, `daily`, or the days listed.
    public var weekdayText: String {
        if weekdays.count == 7 { return "daily" }
        let names = Calendar(identifier: .gregorian).shortWeekdaySymbols
        // Calendar lists Sunday first; ISO starts on Monday.
        func name(_ iso: Int) -> String { names[iso % 7] }
        let days = weekdays.sorted()
        if days.count > 2, days.last! - days.first! == days.count - 1 {
            return "\(name(days.first!)) to \(name(days.last!))"
        }
        return days.map(name).joined(separator: ", ")
    }
}

/// The bundled table of usual flight schedules for US airlines, from `scripts/build_schedule.py`. It says what flights
/// did over the last month it covers, which is a good guide to the next few weeks but not a published schedule.
public struct ScheduleDatabase: Sendable {
    public struct Period: Hashable, Sendable {
        public var first: String
        public var last: String

        /// The last day covered as a month and year, such as `Sep 2026`.
        public var lastMonth: String {
            guard let date = try? Date(last, strategy: .iso8601.year().month().day()) else { return last }
            return date.formatted(.dateTime.month(.abbreviated).year())
        }
    }

    public private(set) var period: Period?
    private var byNumber: [String: [ScheduledFlight]] = [:]
    private var byRoute: [String: [ScheduledFlight]] = [:]
    private var byOrigin: [String: [ScheduledFlight]] = [:]
    private var byDestination: [String: [ScheduledFlight]] = [:]

    public static let bundled: ScheduleDatabase = {
        guard let url = Bundle.module.url(forResource: "schedule", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return ScheduleDatabase(tsv: "") }
        return ScheduleDatabase(tsv: text)
    }()

    public var isEmpty: Bool { byNumber.isEmpty }

    public init(tsv: String) {
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if f.first == "#period", f.count == 3 {
                period = Period(first: f[1], last: f[2])
                continue
            }
            guard f.count == 8, let number = Int(f[1]), let departure = Int(f[4]), let minutes = Int(f[5]),
                let times = Int(f[7]), f[4].count == 4
            else { continue }
            let flight = ScheduledFlight(
                carrier: f[0], number: number, origin: f[2], destination: f[3],
                departureMinute: departure / 100 * 60 + departure % 100, minutes: minutes,
                weekdays: Set(f[6].compactMap { $0.wholeNumberValue }), times: times)
            byNumber["\(f[0])\(number)", default: []].append(flight)
            byRoute[f[2] + f[3], default: []].append(flight)
            byOrigin[f[2], default: []].append(flight)
            byDestination[f[3], default: []].append(flight)
        }
        for key in byNumber.keys { byNumber[key]?.sort { $0.departureMinute < $1.departureMinute } }
        for key in byRoute.keys { byRoute[key]?.sort { $0.departureMinute < $1.departureMinute } }
        for key in byOrigin.keys { byOrigin[key]?.sort { $0.departureMinute < $1.departureMinute } }
    }

    /// The legs a flight number flies, by time of day. A number often covers several, such as a through service.
    public func flights(carrier: String, number: Int) -> [ScheduledFlight] {
        byNumber["\(carrier.uppercased())\(number)"] ?? []
    }

    /// Every flight on a route, by time of day.
    public func flights(from origin: String, to destination: String) -> [ScheduledFlight] {
        byRoute[origin.uppercased() + destination.uppercased()] ?? []
    }

    /// Every flight arriving at an airport. Its time of day is that of the departure, at the other end.
    public func arrivals(at destination: String) -> [ScheduledFlight] {
        byDestination[destination.uppercased()] ?? []
    }

    /// Every flight leaving an airport, by time of day.
    public func departures(from origin: String) -> [ScheduledFlight] {
        byOrigin[origin.uppercased()] ?? []
    }
}

extension ScheduleDatabase {
    /// The next flights to leave an airport by their usual schedules, with the instant each would leave.
    public func upcomingDepartures(from airport: Airport, after now: Date, limit: Int = 10) -> [(
        flight: ScheduledFlight, departure: Date
    )] {
        guard let code = airport.iata, let zone = airport.timeZone else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var found: [(flight: ScheduledFlight, departure: Date)] = []
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else {
                continue
            }
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            guard let year = parts.year, let month = parts.month, let date = parts.day, let weekday = parts.weekday
            else { continue }
            let iso = (weekday + 5) % 7 + 1
            for flight in departures(from: code) where flight.runs(onWeekday: iso) {
                if let times = flight.instants(year: year, month: month, day: date, originZone: zone),
                    times.departure >= now
                {
                    found.append((flight, times.departure))
                }
            }
        }
        return Array(found.sorted { $0.departure < $1.departure }.prefix(limit))
    }
}

extension ScheduleDatabase {
    /// The next flights to land at an airport by their usual schedules, with the instant each would land.
    public func upcomingArrivals(
        at airport: Airport, after now: Date, airports: AirportDatabase = .bundled, limit: Int = 10
    ) -> [(flight: ScheduledFlight, arrival: Date)] {
        guard let code = airport.iata else { return [] }
        var found: [(flight: ScheduledFlight, arrival: Date)] = []
        for flight in arrivals(at: code) {
            guard let zone = airports.airport(code: flight.origin)?.timeZone else { continue }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            // The departure day may be the day before the landing.
            for offset in -1...1 {
                guard
                    let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                    let weekday = Optional(calendar.component(.weekday, from: day)),
                    flight.runs(onWeekday: (weekday + 5) % 7 + 1)
                else { continue }
                let parts = calendar.dateComponents([.year, .month, .day], from: day)
                if let year = parts.year, let month = parts.month, let date = parts.day,
                    let times = flight.instants(year: year, month: month, day: date, originZone: zone),
                    times.arrival >= now, times.arrival < now.addingTimeInterval(24 * 3600)
                {
                    found.append((flight, times.arrival))
                }
            }
        }
        return Array(found.sorted { $0.arrival < $1.arrival }.prefix(limit))
    }
}
