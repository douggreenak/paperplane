import Foundation

/// Something worth telling the user about a watched aircraft or a saved airport.
public struct WatchAlert: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var body: String
}

/// Compares each look at the watched aircraft and saved airports with the one before.
public struct AlertWatcher: Sendable {
    /// Each aircraft costs a feed request per check, so only this many are followed.
    public static let aircraftLimit = 5
    public static let airportLimit = 5
    /// Meters. The wider exit distance stops an aircraft circling the edge from alerting again and again.
    static let overheadRadius = 8000.0
    static let overheadExit = 12_000.0
    /// A change after a longer silence than this could have happened at any time, so it isn't news.
    static let memory: TimeInterval = 1800

    private struct Sighting: Sendable {
        var onGround: Bool
        var isOverhead: Bool
        var time: Date
    }

    private var sightings: [ICAO24: Sighting] = [:]
    private var problems: [String: Set<String>] = [:]

    public init() {}

    public mutating func observe(
        _ state: AircraftState, label: String, near place: Coordinate?, at now: Date
    ) -> [WatchAlert] {
        let before = sightings[state.id].flatMap { now.timeIntervalSince($0.time) <= Self.memory ? $0 : nil }
        let distance = place.map { $0.distance(to: state.coordinate) }
        let limit = before?.isOverhead == true ? Self.overheadExit : Self.overheadRadius
        let isOverhead = !state.onGround && distance.map { $0 <= limit } == true
        sightings[state.id] = Sighting(onGround: state.onGround, isOverhead: isOverhead, time: now)

        var alerts: [WatchAlert] = []
        func alert(_ kind: String, _ title: String, _ body: String) {
            alerts.append(WatchAlert(id: "\(kind).\(state.id.value)", title: title, body: body))
        }
        if let before, before.onGround, !state.onGround {
            alert("takeoff", "\(label) took off", "It's now being received in the air.")
        }
        if let before, !before.onGround, state.onGround {
            alert("landing", "\(label) landed", "It's now being received on the ground.")
        }
        if isOverhead, before?.isOverhead != true {
            alert("overhead", "\(label) is nearly overhead", "It's close to your last Nearby location.")
        }
        return alerts
    }

    /// Problems that weren't there at the last look at this airport. One that clears and returns is new again.
    public mutating func observe(_ notices: [AirportNotice], at code: String) -> [WatchAlert] {
        let known = problems[code] ?? []
        problems[code] = Set(notices.map(\.title))
        var told = known
        return notices.filter { told.insert($0.title).inserted }.map { notice in
            WatchAlert(
                id: "airport.\(code).\(notice.title)", title: "\(code): \(notice.title)",
                body: notice.details.map { "\($0.label): \($0.value)" }.joined(separator: ", "))
        }
    }

    /// One look at everything. Lookups that fail are skipped and tried again next time.
    public mutating func check(
        aircraft: [WatchedAircraft], airports: [Airport], near place: Coordinate?,
        provider: any FlightDataProvider, info: any AirportInfoSource, at now: Date = .now
    ) async -> [WatchAlert] {
        var alerts: [WatchAlert] = []
        for watched in aircraft.prefix(Self.aircraftLimit) {
            guard !Task.isCancelled, let state = try? await provider.state(of: watched.icao24) else { continue }
            alerts += observe(state, label: watched.label, near: place, at: now)
        }
        for airport in airports.filter(\.hasFAAStatus).prefix(Self.airportLimit) {
            guard !Task.isCancelled, let notices = try? await info.notices(iata: airport.code) else { continue }
            alerts += observe(notices, at: airport.code)
        }
        return alerts
    }
}

extension Airport {
    /// The FAA publishes status only for airports it manages: the US and its territories.
    public var hasFAAStatus: Bool {
        guard iata != nil, let icao else { return false }
        return ["K", "PA", "PH", "PG", "TJ", "TI"].contains { icao.hasPrefix($0) }
    }
}
