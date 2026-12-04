import Foundation
import Testing

@testable import PaperplaneCore

struct YearInReviewTests {
    private func flight(_ from: String, _ to: String, _ day: String) throws -> Flight {
        let a = try #require(AirportDatabase.bundled.airport(code: from))
        let b = try #require(AirportDatabase.bundled.airport(code: to))
        let date = try Date("\(day)T20:00:00Z", strategy: .iso8601)
        return Flight(
            number: "XX1", origin: FlightEndpoint(airport: a, times: FlightTimes(scheduled: date)),
            destination: FlightEndpoint(airport: b, times: FlightTimes(scheduled: date.addingTimeInterval(7200))))
    }

    @Test func picksOutWhatWasNew() throws {
        let flights = [
            try flight("ANC", "SEA", "2025-03-01"), try flight("SEA", "ANC", "2026-02-01"),
            try flight("ANC", "LHR", "2026-06-02"), try flight("LHR", "ANC", "2026-06-20"),
        ]
        let now = try Date("2026-12-04T00:00:00Z", strategy: .iso8601)
        let review = try #require(YearInReview(flights, year: 2026, now: now))
        #expect(review.stats.flights.count == 3)
        #expect(review.previous?.flights.count == 1)
        #expect(review.newAirports == ["LHR"])
        #expect(review.newCountries == ["GB"])
        #expect(review.busiestMonth == 6)
        #expect(review.timesAroundEarth > 0.3)
        let first = try #require(YearInReview(flights, year: 2025, now: now))
        #expect(first.previous == nil && first.newAirports == ["ANC", "SEA"])
        #expect(YearInReview(flights, year: 2020, now: now) == nil)
    }
}
