import Foundation
import PaperplaneCore

/// One followed flight as the server keeps it.
struct StoredFlight: Codable, Sendable {
    var revision: Int
    /// Nil once deleted. The empty record stays so that other devices learn of the deletion.
    var value: SyncFlight?
    var watch: Watch?
}

/// The server's own notes about a flight it is watching.
struct Watch: Codable, Sendable {
    var observation: FlightObservation
    var checked: Date?
    var predicted: Date?
    /// The arrival and delay last told to the user, so that small movements aren't news.
    var announcedArrival: Date?
    var announcedDelay: TimeInterval = 0
    var announced: Set<String> = []
    /// The last prediction made before departure, kept for scoring.
    var forecast: DelayPrediction?
}

struct Share: Codable, Sendable {
    var flightID: UUID
    var expires: Date
}

/// A prediction and what then happened.
struct Outcome: Codable, Sendable {
    var number: String
    var predicted: TimeInterval?
    var observed: TimeInterval
    var time: Date
}

struct Database: Codable, Sendable {
    var serverID = UUID().uuidString
    var revision = 0
    var flights: [String: StoredFlight] = [:]
    var events: [ServerEvent] = []
    var lastEvent = 0
    var shares: [String: Share] = [:]
    var outcomes: [Outcome] = []
}

/// All of the server's state, kept in one JSON file that is replaced whole on every change. A household's flights are a
/// small file, and it can be read, copied and backed up with ordinary tools.
public actor Store {
    static let eventLimit = 500
    static let outcomeLimit = 2000
    static let backupsKept = 14

    private(set) var database: Database
    private let file: URL
    private let backups: URL

    public struct Unreadable: Error, CustomStringConvertible {
        public var description: String
    }

    public init(directory: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appending(path: "state.json")
        backups = directory.appending(path: "backups", directoryHint: .isDirectory)
        if manager.fileExists(atPath: file.path) {
            do {
                database = try Self.read(file)
            } catch {
                // Starting empty would soon overwrite whatever is there.
                throw Unreadable(
                    description: "\(file.path) can't be read: \(error). Restore a backup or move the file aside.")
            }
        } else {
            database = Database()
            try Self.write(database, to: file)
        }
    }

    static func read(_ file: URL) throws -> Database {
        try ServerAPI.decoder().decode(Database.self, from: Data(contentsOf: file))
    }

    static func write(_ database: Database, to file: URL) throws {
        try ServerAPI.encoder().encode(database).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    @discardableResult
    func update<Value: Sendable>(_ change: (inout Database) -> Value) throws -> Value {
        var next = database
        let value = change(&next)
        // Only kept if it reached the disk.
        try Self.write(next, to: file)
        database = next
        return value
    }

    // MARK: - Sync

    public func sync(_ request: SyncRequest) throws -> SyncResponse {
        let isSameServer = request.serverID == database.serverID
        let since = isSameServer ? request.since : 0
        var refused: Set<String> = []
        if !request.changes.isEmpty {
            refused = try update { database in
                var refused: Set<String> = []
                for change in request.changes {
                    let key = change.id.uuidString
                    // Revisions from another server say nothing about our copies.
                    let base = isSameServer ? change.base : nil
                    if let existing = database.flights[key] {
                        // Without having seen our copy a device can't overwrite it, and a deletion outlasts edits to
                        // what was deleted. Otherwise the last device to sync wins.
                        if base == nil || (existing.value == nil && base != existing.revision) {
                            refused.insert(key)
                            continue
                        }
                        if let value = change.value, let old = existing.value, value.matches(old) { continue }
                    } else if change.value == nil {
                        continue
                    }
                    database.revision += 1
                    let before = database.flights[key]
                    var watch = before?.watch
                    // What was seen of a flight no longer applies once it's a different flight.
                    if let old = before?.value?.flight, let new = change.value?.flight,
                        old.number != new.number || old.origin.times.scheduled != new.origin.times.scheduled
                            || old.origin.airport.code != new.origin.airport.code
                    {
                        watch = nil
                    }
                    if change.value == nil {
                        watch = nil
                        database.shares = database.shares.filter { $0.value.flightID != change.id }
                        database.events.removeAll { $0.flightID == change.id }
                    }
                    database.flights[key] = StoredFlight(revision: database.revision, value: change.value, watch: watch)
                }
                return refused
            }
        }
        let records = database.flights.compactMap { key, stored -> SyncRecord? in
            guard stored.revision > since || refused.contains(key), let id = UUID(uuidString: key) else { return nil }
            return SyncRecord(id: id, revision: stored.revision, value: stored.value)
        }
        return SyncResponse(
            serverID: database.serverID, revision: database.revision,
            records: records.sorted { $0.revision < $1.revision })
    }

    // MARK: - Reading

    public func flight(_ id: UUID) -> SyncFlight? { database.flights[id.uuidString]?.value }

    func liveFlights() -> [(id: UUID, flight: SyncFlight, watch: Watch)] {
        database.flights.compactMap { key, stored in
            guard let value = stored.value, let id = UUID(uuidString: key) else { return nil }
            return (id, value, stored.watch ?? Watch(observation: FlightObservation(flightID: id)))
        }
        .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func observations() -> [FlightObservation] {
        liveFlights().map(\.watch.observation)
    }

    public func events(after sequence: Int) -> EventPage {
        EventPage(
            serverID: database.serverID, latest: database.lastEvent,
            events: database.events.filter { $0.sequence > sequence })
    }

    /// Saves what a check of one flight found. Ignored when the flight has been changed or deleted meanwhile.
    func record(_ watch: Watch, events: [ServerEvent], outcome: Outcome?, for id: UUID, checking flight: SyncFlight)
        throws
    {
        try update { database in
            guard database.flights[id.uuidString]?.value == flight else { return }
            database.flights[id.uuidString]?.watch = watch
            for var event in events {
                database.lastEvent += 1
                event.sequence = database.lastEvent
                database.events.append(event)
            }
            database.events = Array(database.events.suffix(Self.eventLimit))
            if let outcome {
                database.outcomes = Array((database.outcomes + [outcome]).suffix(Self.outcomeLimit))
            }
        }
    }

    /// Departure delays seen before on this flight number.
    func pastDelays(number: String) -> [TimeInterval] {
        database.outcomes.filter { $0.number == number }.map(\.observed)
    }

    public func accuracy() -> AccuracyReport {
        let errors = database.outcomes.compactMap { outcome in outcome.predicted.map { abs($0 - outcome.observed) } }
        return AccuracyReport(
            scored: errors.count,
            meanError: errors.isEmpty ? nil : errors.reduce(0, +) / Double(errors.count),
            withinFifteenMinutes: errors.count { $0 <= 900 })
    }

    public func serverID() -> String { database.serverID }

    // MARK: - Sharing

    /// The token of the flight's public page, making one if there isn't a current one.
    public func share(_ id: UUID, now: Date) throws -> (token: String, expires: Date)? {
        guard let flight = database.flights[id.uuidString]?.value?.flight else { return nil }
        let expires = max(flight.arrivalTime ?? flight.departureTime ?? now, now).addingTimeInterval(86_400)
        return try update { database in
            database.shares = database.shares.filter { $0.value.expires > now }
            let token = database.shares.first { $0.value.flightID == id }?.key ?? Secret.make()
            database.shares[token] = Share(flightID: id, expires: expires)
            return (token, expires)
        }
    }

    public func stopSharing(_ id: UUID) throws {
        try update { $0.shares = $0.shares.filter { $0.value.flightID != id } }
    }

    func shared(_ token: String, now: Date) -> (flight: Flight, observation: FlightObservation?)? {
        guard let share = database.shares[token], share.expires > now,
            let stored = database.flights[share.flightID.uuidString], let flight = stored.value?.flight
        else { return nil }
        return (flight, stored.watch?.observation)
    }

    // MARK: - Backups

    /// Keeps one copy of the state for each day, and the last two weeks of them.
    public func backUp(now: Date) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: backups, withIntermediateDirectories: true)
        let day = now.formatted(Date.ISO8601FormatStyle().year().month().day())
        let copy = backups.appending(path: "state-\(day).json")
        guard !manager.fileExists(atPath: copy.path) else { return }
        try Self.write(database, to: copy)
        let old = try manager.contentsOfDirectory(atPath: backups.path).filter { $0.hasPrefix("state-") }.sorted()
        for name in old.dropLast(Self.backupsKept) {
            try manager.removeItem(at: backups.appending(path: name))
        }
    }

    /// Replaces the state with a backup. The server must not be running. Devices see a new server and send it anything
    /// it is missing.
    public static func restore(from backup: URL, to directory: URL) throws {
        var database = try read(backup)
        database.serverID = UUID().uuidString
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(database, to: directory.appending(path: "state.json"))
    }
}

public enum Secret {
    /// 128 random bits as hex. The system generator is suitable for secrets.
    public static func make() -> String {
        (0..<16).map { _ in
            let byte = UInt8.random(in: .min ... .max)
            return (byte < 16 ? "0" : "") + String(byte, radix: 16)
        }.joined()
    }

    /// Takes the same time wherever the first difference is.
    public static func matches(_ given: String, _ expected: String) -> Bool {
        let a = Array(given.utf8)
        let b = Array(expected.utf8)
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// The token kept in the data directory, creating it the first time.
    public static func token(in directory: URL) throws -> (token: String, file: URL) {
        let file = directory.appending(path: "token")
        if let kept = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
            kept.count >= Configuration.minimumTokenLength
        {
            return (kept, file)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let token = make() + make()
        try Data((token + "\n").utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return (token, file)
    }
}
