import Foundation

/// Narrows which aircraft are shown. Empty criteria match everything.
public struct AircraftFilter: Codable, Hashable, Sendable {
    /// ICAO airline designator, matched against the start of the callsign.
    public var airline = ""
    public var callsign = ""
    public var registration = ""
    public var typeCode = ""
    /// Meters. Aircraft without an altitude are hidden while a bound is set.
    public var minimumAltitude: Double?
    public var maximumAltitude: Double?
    /// Meters per second.
    public var minimumSpeed: Double?
    public var maximumSpeed: Double?
    /// Categories to show. Empty shows all.
    public var categories: Set<AircraftCategory> = []
    public var militaryOnly = false
    public var hidesGroundTraffic = false
    /// Only aircraft around this airport.
    public var airport: Airport?
    /// Meters, about 27 nautical miles.
    public static let airportRadius = 50_000.0

    public init() {}

    public var isActive: Bool { self != AircraftFilter() }

    public func matches(_ state: AircraftState) -> Bool {
        if hidesGroundTraffic && (state.onGround || state.aircraft.category == .surfaceVehicle) { return false }
        if militaryOnly && state.aircraft.isMilitary != true { return false }
        if let airport, airport.coordinate.distance(to: state.coordinate) > Self.airportRadius { return false }
        if !categories.isEmpty && !categories.contains(state.aircraft.category) { return false }
        if !Self.text(airline, isPrefixOf: state.callsign) { return false }
        if !Self.text(callsign, isContainedIn: state.callsign) { return false }
        if !Self.text(registration, isContainedIn: state.aircraft.registration) { return false }
        if !Self.text(typeCode, isPrefixOf: state.aircraft.typeCode) { return false }
        // Ground traffic counts as altitude zero.
        let altitude = state.onGround ? 0 : state.altitude
        return Self.value(altitude, isBetween: minimumAltitude, and: maximumAltitude)
            && Self.value(state.groundSpeed, isBetween: minimumSpeed, and: maximumSpeed)
    }

    private static func normalized(_ s: String) -> String {
        s.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    private static func text(_ query: String, isPrefixOf value: String?) -> Bool {
        let query = normalized(query)
        return query.isEmpty || value.map { normalized($0).hasPrefix(query) } == true
    }

    private static func text(_ query: String, isContainedIn value: String?) -> Bool {
        let query = normalized(query)
        return query.isEmpty || value.map { normalized($0).contains(query) } == true
    }

    private static func value(_ value: Double?, isBetween low: Double?, and high: Double?) -> Bool {
        if low == nil && high == nil { return true }
        guard let value else { return false }
        return value >= low ?? -.infinity && value <= high ?? .infinity
    }
}
