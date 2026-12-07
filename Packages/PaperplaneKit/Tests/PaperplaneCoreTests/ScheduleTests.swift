import Foundation
import Testing

@testable import PaperplaneCore

@Suite struct ScheduleTests {
    private static let table = """
        #period\t2026-08-27\t2026-09-30
        AS\t65\tSEA\tKTN\t0705\t125\t1234567\t35
        AS\t65\tKTN\tJNU\t0900\t40\t12345\t20
        AS\t66\tANC\tSEA\t2330\t215\t135\t14
        DL\t300\tANC\tSEA\t1015\t200\t1234567\t30
        AS\tbad
        """

    @Test func readsAndLooksUp() {
        let schedule = ScheduleDatabase(tsv: Self.table)
        #expect(schedule.period == ScheduleDatabase.Period(first: "2026-08-27", last: "2026-09-30"))
        let legs = schedule.flights(carrier: "as", number: 65)
        #expect(legs.map(\.origin) == ["SEA", "KTN"])
        #expect(legs[0].departureMinute == 7 * 60 + 5)
        #expect(legs[0].weekdayText == "daily")
        #expect(legs[1].weekdayText == "Mon to Fri")
        #expect(schedule.flights(from: "anc", to: "sea").map(\.designator) == ["DL300", "AS66"])
        #expect(schedule.departures(from: "SEA").count == 1)
        #expect(ScheduleDatabase(tsv: "").isEmpty)
    }

    @Test func fillsTheTimesOnTheChosenDay() throws {
        let airports = AirportDatabase.bundled
        let schedule = ScheduleDatabase(tsv: Self.table)
        let flight = try #require(schedule.flights(carrier: "AS", number: 66).first)
        var draft = FlightDraft(now: Date(timeIntervalSince1970: 1_800_000_000 - 86_400))
        // Departure date is the 15th of January 2027, a Friday.
        #expect(draft.departureISOWeekday == 5)
        #expect(flight.runs(onWeekday: draft.departureISOWeekday))
        let origin = airports.airport(code: "ANC")!
        let destination = airports.airport(code: "SEA")!
        draft.apply(flight, origin: origin, destination: destination)
        #expect(draft.number == "AS66")
        // 23:30 in Anchorage and 3h35 later is 03:05 there and 04:05 in Seattle, which is an hour ahead.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        let leaves = calendar.dateComponents([.hour, .minute], from: draft.departureWall)
        let lands = calendar.dateComponents([.hour, .minute], from: draft.arrivalWall)
        #expect(leaves.hour == 23 && leaves.minute == 30)
        #expect(lands.hour == 4 && lands.minute == 5)
        #expect(abs((draft.duration ?? 0) - 215 * 60) < 1)
    }

    @Test func theBundledTableIsThere() {
        let schedule = ScheduleDatabase.bundled
        #expect(!schedule.isEmpty)
        #expect(schedule.period != nil)
        #expect(!schedule.departures(from: "ATL").isEmpty)
    }
}

@Suite struct AlternativeTests {
    @Test func aMissedConnectionListsLaterFlightsToTheSameDestination() throws {
        let airports = AirportDatabase.bundled
        let schedule = ScheduleDatabase(
            tsv: """
                AS\t66\tSEA\tANC\t1000\t210\t1234567\t30
                AS\t68\tSEA\tANC\t1400\t210\t1234567\t30
                AS\t70\tSEA\tANC\t1800\t210\t1\t30
                AS\t72\tSEA\tANC\t2200\t210\t1234567\t30
                """)
        let seattle = airports.airport(code: "SEA")!
        let anchorage = airports.airport(code: "ANC")!
        let zone = try #require(seattle.timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // A Wednesday.
        let lands = try #require(
            calendar.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: 10, minute: 20)))
        let inbound = Flight(
            number: "AS1",
            origin: FlightEndpoint(
                airport: airports.airport(code: "SFO")!, times: FlightTimes(scheduled: lands.addingTimeInterval(-7200))),
            destination: FlightEndpoint(airport: seattle, times: FlightTimes(scheduled: lands)))
        let outbound = Flight(
            number: "AS 66",
            origin: FlightEndpoint(airport: seattle, times: FlightTimes(scheduled: lands.addingTimeInterval(1800))),
            destination: FlightEndpoint(
                airport: anchorage, times: FlightTimes(scheduled: lands.addingTimeInterval(1800 + 12_600))))
        let connection = try #require(Connection(from: inbound, to: outbound))
        #expect(connection.risk == .tight)
        let found = connection.alternatives(in: schedule)
        // 10:20 plus 45 minutes. AS66 is the flight being connected to, AS70 does not run on Wednesdays.
        #expect(found.map(\.flight.designator) == ["AS68", "AS72"])
        #expect(found[0].arrival.timeIntervalSince(found[0].departure) == 210 * 60)
    }
}

@Suite struct BoardTests {
    @Test func nextDeparturesFollowTheClockAndRollIntoTomorrow() throws {
        let anchorage = AirportDatabase.bundled.airport(code: "ANC")!
        let schedule = ScheduleDatabase(
            tsv: """
                AS\t1\tANC\tSEA\t0600\t200\t1234567\t30
                AS\t2\tANC\tSEA\t1500\t200\t1234567\t30
                AS\t3\tANC\tSEA\t2330\t200\t1234567\t30
                """)
        let zone = try #require(anchorage.timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: 14, minute: 0)))
        let next = schedule.upcomingDepartures(from: anchorage, after: now, limit: 3)
        #expect(next.map(\.flight.number) == [2, 3, 1])
        #expect(next[2].departure > next[1].departure)
    }
}

@Suite struct ArrivalBoardTests {
    @Test func landingsIncludeFlightsThatLeftTheDayBefore() throws {
        let seattle = AirportDatabase.bundled.airport(code: "SEA")!
        let schedule = ScheduleDatabase(
            tsv: """
                AS\t1\tANC\tSEA\t2330\t215\t1234567\t30
                AS\t2\tPDX\tSEA\t1000\t60\t1234567\t30
                """)
        let zone = try #require(seattle.timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // 03:30 in Seattle: AS1 left Anchorage at 23:30 the day before and lands at 04:05 Seattle time.
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: 3, minute: 30)))
        let next = schedule.upcomingArrivals(at: seattle, after: now)
        #expect(next.map(\.flight.number) == [1, 2])
        let first = calendar.dateComponents([.hour, .minute], from: next[0].arrival)
        #expect(first.hour == 4 && first.minute == 5)
    }
}

@Suite struct RouteCheckTests {
    private let seattle = AirportDatabase.bundled.airport(code: "SEA")!
    private let anchorage = AirportDatabase.bundled.airport(code: "ANC")!
    private let portland = AirportDatabase.bundled.airport(code: "PDX")!

    @Test func aPlaneOnTheLineFitsAndOneFarOffDoesNot() {
        let route = FlightRoute(origin: seattle, destination: anchorage)
        let halfway = seattle.coordinate.greatCircle(to: anchorage.coordinate, segments: 2)[1]
        #expect(route.isPlausible(for: halfway))
        #expect(route.fit(of: halfway).offLine < 10_000)
        // Over Florida is nowhere near Seattle to Anchorage.
        #expect(!route.isPlausible(for: Coordinate(latitude: 28, longitude: -81)))
        // Behind the origin, away from the destination.
        #expect(!route.isPlausible(for: portland.coordinate.moved(by: 600_000, bearing: 180)))
    }

    @Test func aMultiLegNumberPicksTheLegBeingFlown() {
        let schedule = ScheduleDatabase(
            tsv: """
                AS\t65\tSEA\tKTN\t0705\t125\t1234567\t35
                AS\t65\tKTN\tJNU\t0900\t40\t1234567\t35
                """)
        let ketchikan = AirportDatabase.bundled.airport(code: "KTN")!
        let juneau = AirportDatabase.bundled.airport(code: "JNU")!
        let between = ketchikan.coordinate.greatCircle(to: juneau.coordinate, segments: 2)[1]
        let leg = schedule.leg(of: "AS65", at: between)
        #expect(leg?.origin.iata == "KTN" && leg?.destination.iata == "JNU")
        #expect(schedule.leg(of: "AS65", at: Coordinate(latitude: 28, longitude: -81)) == nil)
    }
}

@Suite struct SmoothingTests {
    private let id = ICAO24("abc123")!
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func theCorrectionEasesFromTheOldPlaceToTheNewOne() {
        var smoother = PositionSmoother()
        let shown = Coordinate(latitude: 61.0, longitude: -150.0)
        let target = Coordinate(latitude: 61.0, longitude: -149.99)
        smoother.absorb(id, shown: shown, target: target, at: start)
        let first = smoother.smoothed(id, target, at: start)
        #expect(first.distance(to: shown) < 1)
        let middle = smoother.smoothed(id, target, at: start.addingTimeInterval(1.5))
        #expect(middle.distance(to: shown) > 100 && middle.distance(to: target) > 100)
        let done = smoother.smoothed(id, target, at: start.addingTimeInterval(PositionSmoother.duration))
        #expect(done == target)
    }

    @Test func realJumpsAndTinyChangesAreNotSmoothed() {
        var smoother = PositionSmoother()
        let target = Coordinate(latitude: 61.0, longitude: -150.0)
        smoother.absorb(id, shown: Coordinate(latitude: 62.0, longitude: -150.0), target: target, at: start)
        #expect(smoother.smoothed(id, target, at: start) == target)
        smoother.absorb(id, shown: Coordinate(latitude: 61.00001, longitude: -150.0), target: target, at: start)
        #expect(smoother.smoothed(id, target, at: start) == target)
    }

    @Test func itWorksAcrossTheDateLine() {
        var smoother = PositionSmoother()
        let shown = Coordinate(latitude: 10, longitude: 179.999)
        let target = Coordinate(latitude: 10, longitude: -179.999)
        smoother.absorb(id, shown: shown, target: target, at: start)
        #expect(smoother.smoothed(id, target, at: start).distance(to: shown) < 1)
    }
}
