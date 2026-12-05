import Foundation
import Testing

@testable import PaperplaneCore

struct QuickFlightTests {
    /// 2027-03-01 09:00 as a wall time.
    private let nine = Date(timeIntervalSince1970: 1_803_891_600)

    @Test func estimatesArrivalInTheDestinationsTime() throws {
        let flight = try QuickFlight(number: "as 65", origin: "anc", destination: "SEA", departureWall: nine).flight()
        #expect(flight.number == "AS65")
        let times = try (#require(flight.origin.times.scheduled), #require(flight.destination.times.scheduled))
        let hours = times.1.timeIntervalSince(times.0) / 3600
        #expect(hours > 3 && hours < 4)
        let zone = try #require(flight.destination.airport.timeZone)
        // Seattle is an hour ahead of Anchorage.
        #expect(abs(WallClock.wall(from: times.1, in: zone).timeIntervalSince(nine) / 3600 - (hours + 1)) < 0.01)
    }

    @Test func rejectsUnknownAirportsAndImpossibleTimes() {
        #expect(throws: QuickFlight.Failure.unknownAirport("QQQ")) {
            try QuickFlight(number: "AS1", origin: "QQQ", destination: "SEA", departureWall: nine).flight()
        }
        #expect(throws: QuickFlight.Failure.invalid([.arrivalNotAfterDeparture])) {
            try QuickFlight(
                number: "AS1", origin: "ANC", destination: "SEA", departureWall: nine,
                arrivalWall: nine.addingTimeInterval(-7200)
            ).flight()
        }
    }

    @Test func answersDescribeWhatTheTimesSay() throws {
        let flight = try #require(
            GlanceFlight(
                try QuickFlight(number: "AS65", origin: "ANC", destination: "SEA", departureWall: nine).flight()))
        let before = flight.departure.addingTimeInterval(-86_400)
        #expect(FlightAnswers.status(flight, at: before).hasPrefix("AS65, ANC to SEA: scheduled, departs "))
        #expect(
            FlightAnswers.status(flight, at: flight.departure.addingTimeInterval(60)).contains("in flight, due at "))
        #expect(FlightAnswers.list([flight], at: before).hasPrefix("You have 1 upcoming. AS65, ANC to SEA, "))
        #expect(FlightAnswers.list([flight], at: flight.arrival.addingTimeInterval(1)).contains("no upcoming"))
    }
}
