import Foundation
import Testing

@testable import PaperplaneCore

@Suite struct OnTimeTests {
    private static let table = """
        #period\t2025-10\t2026-09
        F\tAS\t65\tANC\tSEA\t100\t2\t0\t95\t19\t97\t10\t1900
        F\tAS\t67\tANC\tSEA\t50\t0\t0\t50\t5\t50\t5\t250
        F\tDL\t300\tANC\tSEA\t60\t0\t0\t60\t6\t60\t6\t300
        A\tAS\t\t\t\t1000\t10\t1\t980\t196\t985\t100\t9800
        P\t\t\tANC\t\t400\t4\t0\t390\t60\t400\t40\t3000
        Q\t\t\t\tSEA\t800\t8\t0\t780\t100\t785\t70\t5000
        F\tAS\t9\tANC\tSEA\t5\t0\t0\t5\t5\t5\t5\t300
        """

    @Test func readsEachKindOfRow() {
        let database = OnTimeDatabase(tsv: Self.table)
        #expect(database.period == OnTimeDatabase.Period(first: "2025-10", last: "2026-09"))
        let flight = database.flight(carrier: "as", number: 65, origin: "anc", destination: "SEA")
        #expect(flight?.arrived == 95)
        #expect(flight?.onTimeShare == 0.8)
        #expect(flight?.averageLateMinutes == 100)
        #expect(flight?.cancelledShare == 0.02)
        #expect(database.airline("AS")?.late == 196)
        #expect(database.departures(from: "ANC")?.departedOnTimeShare == 0.9)
        #expect(database.arrivals(at: "SEA")?.arrived == 780)
    }

    @Test func routeAddsTheFlightNumbersTogetherAndRanksAirlines() {
        let database = OnTimeDatabase(tsv: Self.table)
        let alaska = database.route(carrier: "AS", origin: "ANC", destination: "SEA")
        #expect(alaska?.arrived == 150)
        let ranked = database.airlines(origin: "ANC", destination: "SEA").map(\.carrier)
        // AS arrives on time 121 times in 150, DL 54 in 60.
        #expect(ranked == ["DL", "AS"])
    }

    @Test func tooFewFlightsSayNothing() {
        let database = OnTimeDatabase(tsv: Self.table)
        #expect(database.flight(carrier: "AS", number: 9, origin: "ANC", destination: "SEA")?.onTimeShare == nil)
        #expect(OnTimeRecord().onTimeShare == nil)
        #expect(OnTimeDatabase(tsv: "").isEmpty)
        #expect(OnTimeDatabase(tsv: "F\tAS\tnot a row").isEmpty)
    }

    @Test func flightNumbersLoseTheirCarrierAndZeros() {
        #expect(OnTimeDatabase.number(of: "AS 0065", carrier: "AS") == 65)
        #expect(OnTimeDatabase.number(of: "AS65", carrier: "AS") == 65)
        #expect(OnTimeDatabase.number(of: "DL65", carrier: "AS") == nil)
        #expect(OnTimeDatabase.number(of: "AS65X", carrier: "AS") == nil)
    }

    @Test func theBundledTableIsThere() {
        let database = OnTimeDatabase.bundled
        #expect(!database.isEmpty)
        #expect(database.period != nil)
        #expect(database.airline("DL")?.onTimeShare != nil)
        #expect(database.departures(from: "ATL")?.departedOnTimeShare != nil)
    }
}

@Suite struct MessageTextTests {
    @Test func aFlightReadsAsACardAndAsText() throws {
        let leaves = Date(timeIntervalSince1970: 1_800_000_000)
        let airports = AirportDatabase.bundled
        var flight = Flight(
            number: "AS65",
            origin: FlightEndpoint(airport: airports.airport(code: "ANC")!, times: FlightTimes(scheduled: leaves)),
            destination: FlightEndpoint(
                airport: airports.airport(code: "SEA")!,
                times: FlightTimes(scheduled: leaves.addingTimeInterval(12_000))))
        flight.origin.gate = "C3"
        let glance = try #require(GlanceFlight(flight))
        #expect(glance.messageCaption == "AS65 ANC → SEA")
        #expect(glance.messageStatus(at: leaves.addingTimeInterval(600)) == "In flight, gate C3")
        let text = glance.messageText(at: leaves.addingTimeInterval(600))
        #expect(text.hasPrefix("AS65 ANC → SEA. In flight, gate C3. Departs "))
        #expect(text.contains("Arrives"))
        let later = GlanceFlight.upcoming(in: [glance], at: leaves.addingTimeInterval(86_400))
        #expect(later.isEmpty)
        #expect(GlanceFlight.upcoming(in: [glance], at: leaves).count == 1)
    }
}
