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
}
