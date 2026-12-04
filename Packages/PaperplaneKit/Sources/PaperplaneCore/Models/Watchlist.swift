import Foundation

public struct WatchedAircraft: Codable, Hashable, Sendable, Identifiable {
    public var icao24: ICAO24
    public var registration: String?
    public var label: String
    /// Optional group name, such as a fleet.
    public var group: String

    public var id: ICAO24 { icao24 }

    public init(icao24: ICAO24, registration: String? = nil, label: String, group: String = "") {
        self.icao24 = icao24
        self.registration = registration
        self.label = label
        self.group = group
    }
}

/// The saved aircraft. Kept as JSON so it fits in user defaults.
public struct Watchlist: Hashable, Sendable {
    public private(set) var items: [WatchedAircraft]

    public init(items: [WatchedAircraft] = []) {
        self.items = items
    }

    /// Unreadable storage gives an empty list.
    public init(json: String) {
        items = (try? JSONDecoder().decode([WatchedAircraft].self, from: Data(json.utf8))) ?? []
    }

    public var json: String {
        (try? JSONEncoder().encode(items)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    public func contains(_ icao24: ICAO24) -> Bool { items.contains { $0.icao24 == icao24 } }

    /// Adds the aircraft, replacing any entry for the same airframe.
    public mutating func add(_ item: WatchedAircraft) {
        if let index = items.firstIndex(where: { $0.icao24 == item.icao24 }) {
            items[index] = item
        } else {
            items.append(item)
        }
    }

    public mutating func remove(_ icao24: ICAO24) {
        items.removeAll { $0.icao24 == icao24 }
    }

    /// Groups in alphabetical order, ungrouped first.
    public var grouped: [(group: String, items: [WatchedAircraft])] {
        Dictionary(grouping: items, by: \.group)
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { ($0.key, $0.value.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }) }
    }
}
