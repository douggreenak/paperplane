import Foundation

/// What one device remembers about the server, so it can tell what has changed on either side since.
public struct SyncState: Codable, Hashable, Sendable {
    public struct Known: Codable, Hashable, Sendable {
        public var revision: Int
        public var value: SyncFlight
    }

    public var serverID: String?
    public var revision = 0
    public var known: [UUID: Known] = [:]

    public init() {}

    /// What this device has added, edited or removed since it last heard from the server.
    public func request(for local: [UUID: SyncFlight]) -> SyncRequest {
        var changes: [SyncChange] = []
        for (id, value) in local {
            if let before = known[id] {
                if !before.value.matches(value) {
                    changes.append(SyncChange(id: id, base: before.revision, value: value))
                }
            } else {
                changes.append(SyncChange(id: id, base: nil, value: value))
            }
        }
        for (id, before) in known where local[id] == nil {
            changes.append(SyncChange(id: id, base: before.revision, value: nil))
        }
        return SyncRequest(
            since: revision, serverID: serverID, changes: changes.sorted { $0.id.uuidString < $1.id.uuidString })
    }

    /// Takes in the server's answer and returns what to change locally; a nil value means delete. A flight edited here
    /// while the request was on its way is left alone, to be sent next time.
    public mutating func apply(
        _ response: SyncResponse, sent: [UUID: SyncFlight], current: [UUID: SyncFlight]
    ) -> [UUID: SyncFlight?] {
        if response.serverID != serverID {
            // Revisions from another server mean nothing here.
            known = [:]
            serverID = response.serverID
        }
        revision = response.revision
        var updates: [UUID: SyncFlight?] = [:]
        for record in response.records {
            let before = sent[record.id]
            let now = current[record.id]
            let editedMeanwhile =
                switch (before, now) {
                case (nil, nil): false
                case (let a?, let b?): !a.matches(b)
                default: true
                }
            if let value = record.value {
                known[record.id] = Known(revision: record.revision, value: value)
                if !editedMeanwhile && now.map({ !$0.matches(value) }) != false {
                    updates.updateValue(value, forKey: record.id)
                }
            } else {
                known[record.id] = nil
                if !editedMeanwhile && now != nil {
                    updates.updateValue(nil, forKey: record.id)
                }
            }
        }
        return updates
    }
}
