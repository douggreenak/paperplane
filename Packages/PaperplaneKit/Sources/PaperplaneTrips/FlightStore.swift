import Foundation
import PaperplaneCore
import SwiftData

extension FollowedFlight {
    public func flight() throws -> Flight {
        try JSONDecoder().decode(Flight.self, from: payload)
    }

    func update(from flight: Flight) throws {
        flightID = flight.id
        number = flight.number
        departure = flight.origin.times.scheduled ?? flight.origin.times.best ?? .distantPast
        payload = try JSONEncoder().encode(flight)
    }
}

/// Reads and writes the user's flights.
@MainActor
public struct FlightStore {
    public let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: PaperplaneSchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        return try ModelContainer(
            for: schema, migrationPlan: PaperplaneMigrationPlan.self, configurations: configuration)
    }

    /// Adds the flight, or updates the stored copy with the same id. Notes and trip are preserved.
    @discardableResult
    public func follow(_ flight: Flight) throws -> FollowedFlight {
        let record = try record(for: flight.id) ?? FollowedFlight()
        try record.update(from: flight)
        if record.modelContext == nil { context.insert(record) }
        try context.save()
        return record
    }

    public func setNotes(_ notes: String, flight id: UUID) throws {
        guard let record = try record(for: id) else { return }
        record.notes = notes
        try context.save()
    }

    // MARK: - Trips

    @discardableResult
    public func createTrip(named name: String) throws -> Trip {
        let trip = Trip(name: name)
        context.insert(trip)
        try context.save()
        return trip
    }

    public func trips() throws -> [Trip] {
        try context.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    /// Moves a flight into a trip, or out of any trip when `trip` is nil.
    public func assign(flight id: UUID, to trip: Trip?) throws {
        guard let record = try record(for: id) else { return }
        record.trip = trip
        try context.save()
    }

    /// Deletes the trip but keeps its flights.
    public func delete(_ trip: Trip) throws {
        for flight in trip.flights ?? [] { flight.trip = nil }
        context.delete(trip)
        try context.save()
    }

    // MARK: - Removing flights

    public func unfollow(id: UUID) throws {
        guard let record = try record(for: id) else { return }
        context.delete(record)
        try context.save()
    }

    /// All followed flights, earliest departure first.
    public func flights() throws -> [FollowedFlight] {
        try context.fetch(FetchDescriptor<FollowedFlight>(sortBy: [SortDescriptor(\.departure)]))
    }

    public func record(for id: UUID) throws -> FollowedFlight? {
        var descriptor = FetchDescriptor<FollowedFlight>(predicate: #Predicate { $0.flightID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func cache(_ payload: Data, forKey key: String, expiresAt: Date) throws {
        for old in try cached(key) { context.delete(old) }
        context.insert(CachedRecord(key: key, payload: payload, expiresAt: expiresAt))
        try context.save()
    }

    public func cachedPayload(forKey key: String, now: Date = .now) throws -> Data? {
        try cached(key).first { $0.expiresAt > now }?.payload
    }

    private func cached(_ key: String) throws -> [CachedRecord] {
        try context.fetch(FetchDescriptor<CachedRecord>(predicate: #Predicate { $0.key == key }))
    }
}
