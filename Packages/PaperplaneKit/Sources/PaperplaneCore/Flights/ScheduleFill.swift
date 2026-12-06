import Foundation

extension FlightDraft {
    private static var wallCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        return calendar
    }

    /// The weekday of the departure date, 1 for Monday to 7 for Sunday.
    public var departureISOWeekday: Int {
        let weekday = Self.wallCalendar.component(.weekday, from: departureWall)
        return (weekday + 5) % 7 + 1
    }

    /// Fills in the route and the times of a usual schedule, for the day already chosen. The airports must be ones
    /// whose time zones are known, or only the route and number are set.
    public mutating func apply(_ flight: ScheduledFlight, origin: Airport, destination: Airport) {
        number = flight.designator
        self.origin = origin
        self.destination = destination
        guard let from = origin.timeZone, let to = destination.timeZone else { return }
        let day = Self.wallCalendar.dateComponents([.year, .month, .day], from: departureWall)
        guard
            let wall = Self.wallCalendar.date(
                from: DateComponents(
                    year: day.year, month: day.month, day: day.day, hour: flight.departureMinute / 60,
                    minute: flight.departureMinute % 60))
        else { return }
        departureWall = wall
        let landing = WallClock.instant(fromWall: wall, in: from).addingTimeInterval(TimeInterval(flight.minutes * 60))
        arrivalWall = WallClock.wall(from: landing, in: to)
    }
}
