import Foundation
import SwiftData

// Every attribute has a default and there are no unique constraints, so the
// schema stays compatible with CloudKit mirroring (see docs/PERSISTENCE.md).

public enum PaperplaneSchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [FollowedFlight.self, Trip.self, CachedRecord.self]
    }

    @Model
    public final class Trip {
        public var id: UUID = UUID()
        public var name: String = ""
        public var notes: String = ""
        public var createdAt: Date = Date()
        @Relationship(deleteRule: .nullify, inverse: \FollowedFlight.trip)
        public var flights: [FollowedFlight]? = []

        public init(name: String, notes: String = "") {
            self.name = name
            self.notes = notes
        }
    }

    @Model
    public final class FollowedFlight {
        /// Matches `Flight.id`.
        public var flightID: UUID = UUID()
        public var number: String = ""
        public var departure: Date = Date.distantPast
        public var notes: String = ""
        /// JSON-encoded `Flight`. The columns above are copies used for queries.
        public var payload: Data = Data()
        public var trip: Trip?

        public init() {}
    }

    /// Reference data and provider responses worth keeping between launches.
    @Model
    public final class CachedRecord {
        public var key: String = ""
        public var payload: Data = Data()
        public var expiresAt: Date = Date.distantPast

        public init(key: String, payload: Data, expiresAt: Date) {
            self.key = key
            self.payload = payload
            self.expiresAt = expiresAt
        }
    }
}

public typealias Trip = PaperplaneSchemaV1.Trip
public typealias FollowedFlight = PaperplaneSchemaV1.FollowedFlight
public typealias CachedRecord = PaperplaneSchemaV1.CachedRecord

/// Add new schema versions and their stages here. Never edit a shipped version in place.
public enum PaperplaneMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [PaperplaneSchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}
