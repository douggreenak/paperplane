import Foundation
import Testing

@testable import PaperplaneCore

private let database = AirportDatabase.bundled

private func utc(_ text: String) -> Date {
    try! Date(text, strategy: .iso8601)
}

private func draft() -> FlightDraft {
    var draft = FlightDraft(now: utc("2026-12-01T00:00:00Z"))
    draft.number = "as 65"
    draft.origin = database.airport(code: "ANC")
    draft.destination = database.airport(code: "SEA")
    draft.departureWall = utc("2026-12-10T08:00:00Z")
    draft.arrivalWall = utc("2026-12-10T12:30:00Z")
    return draft
}

struct AirportDatabaseTests {
    @Test func bundledDataLoads() throws {
        #expect(database.count > 8000)
        let anchorage = try #require(database.airport(code: "panc"))
        #expect(anchorage.iata == "ANC")
        #expect(anchorage.timeZoneIdentifier == "America/Anchorage")
    }

    @Test func searchRanksCodesThenMajorCityAirports() {
        #expect(database.search("SEA").first?.iata == "SEA")
        #expect(database.search("anchorage").first?.iata == "ANC")
        #expect(database.search("zurich").first?.iata == "ZRH")
        #expect(database.search("a").isEmpty)
    }

    @Test func skipsMalformedRows() {
        #expect(AirportDatabase(tsv: "bad\nAAA\tAAAA\tName\t\tUS\t1\t2\t\t10\t\n").count == 1)
    }
}

struct FlightDraftTests {
    @Test func buildsFlightWithLocalTimes() throws {
        let flight = try #require(draft().makeFlight())
        #expect(flight.number == "AS65")
        // Anchorage is UTC-9 and Seattle UTC-8 in December.
        #expect(flight.departureTime == utc("2026-12-10T17:00:00Z"))
        #expect(flight.arrivalTime == utc("2026-12-10T20:30:00Z"))
        #expect(flight.duration == 3.5 * 3600)
    }

    @Test func editingRoundTripsAndKeepsIdentity() throws {
        var original = try #require(draft().makeFlight())
        original.callsign = "ASA65"
        var edit = FlightDraft(editing: original)
        #expect(edit.departureWall == draft().departureWall)
        #expect(edit.makeFlight() == original)
        edit.number = "AS66"
        let changed = try #require(edit.makeFlight())
        #expect(changed.id == original.id)
        #expect(changed.callsign == nil)
    }

    @Test func reportsProblems() {
        var bad = draft()
        bad.arrivalWall = bad.departureWall.addingTimeInterval(-3 * 3600)
        #expect(bad.problems == [.arrivalNotAfterDeparture])
        bad = draft()
        bad.destination = bad.origin
        #expect(bad.problems.contains(.sameAirport))
        bad.destination?.timeZoneIdentifier = nil
        #expect(bad.makeFlight() == nil)
        #expect(FlightDraft().problems == [.missingNumber, .missingOrigin, .missingDestination])
    }

    @Test func wallClockAcrossDaylightSaving() {
        let zone = TimeZone(identifier: "America/Anchorage")!
        let wall = utc("2026-07-01T08:00:00Z")
        let instant = WallClock.instant(fromWall: wall, in: zone)
        #expect(instant == utc("2026-07-01T16:00:00Z"))
        #expect(WallClock.wall(from: instant, in: zone) == wall)
    }
}

struct FlightScheduleTests {
    let flight = draft().makeFlight()!
    var departure: Date { flight.departureTime! }
    var arrival: Date { flight.arrivalTime! }

    @Test func statusFollowsTheClock() {
        #expect(flight.expectedStatus(at: departure - 3600) == .scheduled)
        #expect(flight.expectedStatus(at: departure - 60) == .boarding)
        #expect(flight.expectedStatus(at: departure + 60) == .enRoute)
        #expect(flight.expectedStatus(at: arrival + 60) == .arrived)
        var cancelled = flight
        cancelled.status = .cancelled
        #expect(cancelled.expectedStatus(at: arrival) == .cancelled)
        #expect(!cancelled.isLiveTrackable(at: departure))
    }

    @Test func windows() {
        #expect(!flight.isLiveTrackable(at: departure - 7200))
        #expect(flight.isLiveTrackable(at: departure))
        #expect(!flight.isLiveTrackable(at: departure + 86_400))
        #expect(!flight.isPast(at: arrival + 3600))
        #expect(flight.isPast(at: arrival + 4 * 3600))
        #expect(!flight.isInboundTrackable(at: departure - 3600))
        var tail = flight
        tail.registration = "N100PP"
        #expect(tail.isInboundTrackable(at: departure - 3600))
        #expect(flight.timeline(at: departure).map(\.isPast) == [true, true, false])
    }

    @Test func progressAndPlausibility() {
        let a = flight.origin.airport.coordinate
        let b = flight.destination.airport.coordinate
        let midway = a.moved(by: flight.distance / 2, bearing: a.bearing(to: b))
        var state = sample()
        state.coordinate = midway
        state.groundSpeed = 200
        let progress = FlightProgress(flight: flight, state: state, now: departure)
        #expect(abs(progress.fraction - 0.5) < 0.01)
        #expect(progress.estimatedArrival != nil)
        #expect(FlightProgress.isPlausible(midway, for: flight))
        #expect(!FlightProgress.isPlausible(Coordinate(latitude: 51, longitude: 0), for: flight))
    }
}

struct FlightTrackerTests {
    let clock = FakeClock()
    var tracker: FlightTracker {
        FlightTracker(provider: MockProvider(clock: clock), directory: MockRouteDirectory())
    }

    private func flight(number: String, registration: String? = nil) -> Flight {
        var d = draft()
        d.number = number
        d.registration = registration ?? ""
        return d.makeFlight()!
    }

    @Test func findsByFlightNumber() async throws {
        #expect(try await tracker.callsigns(forFlightNumber: "PP 105") == ["PPL105"])
        #expect(try await tracker.aircraft(for: flight(number: "PP105"))?.callsign == "PPL105")
        #expect(try await tracker.route(forFlightNumber: "PP105")?.callsign == "PPL105")
        #expect(try await tracker.aircraft(for: flight(number: "PP999")) == nil)
    }

    @Test func fallsBackToRegistration() async throws {
        let found = try await tracker.aircraft(for: flight(number: "PP999", registration: "n103pp"))
        #expect(found?.callsign == "PPL103")
    }

    @Test func inboundAircraft() async throws {
        let status = try await tracker.inbound(for: flight(number: "PP1", registration: "N103PP"), now: clock.now())
        // The mock route ends in Seattle, not Anchorage, so it isn't inbound.
        guard case .elsewhere = status else {
            Issue.record("unexpected \(status)")
            return
        }
        #expect(try await tracker.inbound(for: flight(number: "PP1"), now: clock.now()) == .notSeen)
    }
}
