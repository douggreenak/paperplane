import Foundation
import PaperplaneCore
import SwiftData
import Testing

@testable import PaperplaneTrips

@MainActor
struct FlightStoreTests {
    let container: ModelContainer
    let store: FlightStore

    init() throws {
        container = try FlightStore.makeContainer(inMemory: true)
        store = FlightStore(context: container.mainContext)
    }

    private func flight(_ number: String, departing: TimeInterval) -> Flight {
        let airport = Airport(iata: "ANC", name: "Anchorage", coordinate: Coordinate(latitude: 61.17, longitude: -150))
        return Flight(
            number: number,
            origin: FlightEndpoint(
                airport: airport, times: FlightTimes(scheduled: Date(timeIntervalSince1970: departing))),
            destination: FlightEndpoint(airport: airport)
        )
    }

    @Test func followsSortsAndUpdatesWithoutDuplicates() throws {
        var later = flight("AS2", departing: 200)
        try store.follow(later)
        try store.follow(flight("AS1", departing: 100))
        later.status = .cancelled
        try store.follow(later)

        let records = try store.flights()
        #expect(records.map(\.number) == ["AS1", "AS2"])
        #expect(try records[1].flight().status == .cancelled)
    }

    @Test func unfollowRemoves() throws {
        let one = flight("AS1", departing: 1)
        try store.follow(one)
        try store.unfollow(id: one.id)
        #expect(try store.flights().isEmpty)
    }

    @Test func cacheExpiresAndReplaces() throws {
        let now = Date(timeIntervalSince1970: 1000)
        try store.cache(Data([1]), forKey: "k", expiresAt: now + 10)
        try store.cache(Data([2]), forKey: "k", expiresAt: now + 10)
        #expect(try store.cachedPayload(forKey: "k", now: now) == Data([2]))
        #expect(try store.cachedPayload(forKey: "k", now: now + 11) == nil)
    }

    @Test func tripsHoldFlightsAndSurviveEdits() throws {
        var one = flight("AS1", departing: 1)
        try store.follow(one)
        let trip = try store.createTrip(named: "Winter")
        try store.assign(flight: one.id, to: trip)
        try store.setNotes("window seat", flight: one.id)
        one.status = .cancelled
        try store.follow(one)

        let record = try #require(try store.record(for: one.id))
        #expect(record.notes == "window seat")
        #expect(record.trip?.name == "Winter")

        try store.delete(trip)
        #expect(try store.trips().isEmpty)
        #expect(try store.flights().count == 1)
        #expect(try store.record(for: one.id)?.trip == nil)
    }

    @Test func splitsUpcomingAndPast() throws {
        try store.follow(flight("OLD1", departing: 0))
        try store.follow(flight("OLD2", departing: 100))
        try store.follow(flight("NEW2", departing: 2_000_000))
        try store.follow(flight("NEW1", departing: 1_000_000))
        let sections = FlightSections(try store.flights(), now: Date(timeIntervalSince1970: 500_000))
        #expect(sections.upcoming.map(\.record.number) == ["NEW1", "NEW2"])
        #expect(sections.past.map(\.record.number) == ["OLD2", "OLD1"])
    }
}
