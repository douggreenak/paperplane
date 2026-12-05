# Persistence

SwiftData, in the `PaperplaneTrips` module.

## Schema and migrations

- Models live inside a `VersionedSchema` (`PaperplaneSchemaV1`)
- `PaperplaneMigrationPlan` lists every version and stage
- To change a shipped model: copy it into a new schema version, add a stage, and repoint the type aliases
- `FollowedFlight` stores the whole `Flight` as JSON plus a few columns for queries. Changes to `Flight` must stay
  decodable (new fields optional)

## CloudKit sync evaluation

SwiftData can mirror to CloudKit with little code, but:

- Every attribute needs a default or must be optional, relationships must be optional, and unique constraints are
  not allowed. The V1 schema already follows these rules
- The iCloud capability needs a paid Apple Developer membership and real code signing
- It does not help a later Android client or the self-hosted backend

**Decision:** the store stays local (`cloudKitDatabase: .none`). Devices sync through the optional self-hosted
server instead (#49). What a device last saw of the server is kept in the same store as the flights, so that an empty
store is never mistaken for deleted flights.
