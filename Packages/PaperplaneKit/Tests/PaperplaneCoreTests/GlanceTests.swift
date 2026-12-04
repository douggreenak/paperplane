import Foundation
import Testing

@testable import PaperplaneCore

struct GlanceTests {
    private func flight(departing: TimeInterval, cancelled: Bool = false) -> GlanceFlight {
        let airport = Airport(iata: "ANC", name: "A", coordinate: Coordinate(latitude: 61, longitude: -150))
        var flight = Flight(
            number: "AS1",
            origin: FlightEndpoint(
                airport: airport, times: FlightTimes(scheduled: Date(timeIntervalSince1970: departing)), gate: "C4"),
            destination: FlightEndpoint(
                airport: airport, times: FlightTimes(scheduled: Date(timeIntervalSince1970: departing + 3600))))
        if cancelled { flight.status = .cancelled }
        return GlanceFlight(flight)!
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        return calendar
    }

    @Test func nextFlightSkipsPastAndCancelled() {
        let flights = [
            flight(departing: 0), flight(departing: 50_000, cancelled: true), flight(departing: 90_000),
            flight(departing: 60_000),
        ]
        #expect(
            GlanceFlight.next(in: flights, at: Date(timeIntervalSince1970: 10_000))?.departure.timeIntervalSince1970
                == 60_000)
        #expect(
            GlanceFlight.next(in: flights, at: Date(timeIntervalSince1970: 1000))?.departure.timeIntervalSince1970 == 0)
    }

    @Test func storeRoundTrips() throws {
        let defaults = try #require(UserDefaults(suiteName: "paperplane.tests.glance"))
        defer { defaults.removePersistentDomain(forName: "paperplane.tests.glance") }
        let flights = [flight(departing: 5)]
        GlanceStore.save(flights, to: defaults)
        #expect(GlanceStore.load(from: defaults) == flights)
    }

    @Test func watchMessagesRoundTrip() throws {
        let flights = [flight(departing: 5)]
        let data = try #require(GlanceStore.data(in: GlanceStore.message(flights)))
        #expect(GlanceStore.flights(from: data) == flights)
        #expect(GlanceStore.data(in: ["other": 1]) == nil)
        #expect(GlanceStore.flights(from: Data("junk".utf8)) == nil)
    }

    @Test func plansOnlyFutureEnabledReminders() {
        var preferences = ReminderPreferences()
        let one = flight(departing: 200_000)
        #expect(ReminderPlanner.plan([one], preferences: preferences, now: .distantPast).isEmpty)
        preferences.isEnabled = true
        preferences.hasQuietHours = false
        let all = ReminderPlanner.plan(
            [one], preferences: preferences, now: Date(timeIntervalSince1970: 0), calendar: utc)
        #expect(all.map { $0.date.timeIntervalSince1970 } == [113_600, 197_600, 203_600])
        #expect(all[1].body.contains("Gate C4"))
        #expect(
            ReminderPlanner.plan([one], preferences: preferences, now: Date(timeIntervalSince1970: 198_000)).count == 1)
        #expect(ReminderPlanner.plan([one], preferences: preferences, muted: [one.id], now: .distantPast).isEmpty)
        let many = (0..<40).map { flight(departing: 1_000_000 + Double($0) * 10_000) }
        #expect(ReminderPlanner.plan(many, preferences: preferences, now: .distantPast).count == ReminderPlanner.limit)
    }

    @Test func quietHoursWrapMidnight() {
        var preferences = ReminderPreferences()
        #expect(preferences.isQuiet(hour: 23) && preferences.isQuiet(hour: 3))
        #expect(!preferences.isQuiet(hour: 7) && !preferences.isQuiet(hour: 21))
        preferences.quietStart = 1
        preferences.quietEnd = 5
        #expect(preferences.isQuiet(hour: 1) && !preferences.isQuiet(hour: 5))
        preferences.hasQuietHours = false
        #expect(!preferences.isQuiet(hour: 2))
        #expect(ReminderPreferences(json: preferences.json) == preferences)
        #expect(ReminderPreferences(json: "junk") == ReminderPreferences())
    }
}

struct ShareTextTests {
    @Test func listsRouteTimesAndGate() {
        let airport = Airport(
            iata: "ANC", name: "A", coordinate: Coordinate(latitude: 61, longitude: -150),
            timeZoneIdentifier: "America/Anchorage")
        var flight = Flight(
            number: "AS1",
            origin: FlightEndpoint(airport: airport, times: FlightTimes(scheduled: .distantFuture), gate: "C4"),
            destination: FlightEndpoint(airport: airport))
        let lines = flight.shareText.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0] == "AS1: ANC → ANC")
        #expect(lines[1].hasPrefix("Departs ") && lines[1].hasSuffix(", gate C4"))
        flight.status = .cancelled
        #expect(flight.shareText.contains("Cancelled"))
    }
}
