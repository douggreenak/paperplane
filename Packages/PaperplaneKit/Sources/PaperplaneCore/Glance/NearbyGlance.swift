import Foundation

/// Where the nearby widget looks when it can't get a position of its own, and the units to show.
public struct NearbyPlace: Codable, Equatable, Sendable {
    public var coordinate: Coordinate

    private static let key = "nearbyPlace"
    private static let unitsKey = "glanceUnits"

    public static func save(
        _ coordinate: Coordinate, to defaults: UserDefaults? = UserDefaults(suiteName: GlanceStore.appGroup)
    ) {
        defaults?.set(try? JSONEncoder().encode(NearbyPlace(coordinate: coordinate)), forKey: key)
    }

    public static func load(
        from defaults: UserDefaults? = UserDefaults(suiteName: GlanceStore.appGroup)
    ) -> Coordinate? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return (try? JSONDecoder().decode(NearbyPlace.self, from: data))?.coordinate
    }

    public static func saveUnits(
        _ units: UnitSystem, to defaults: UserDefaults? = UserDefaults(suiteName: GlanceStore.appGroup)
    ) {
        defaults?.set(units.rawValue, forKey: unitsKey)
    }

    public static func units(from defaults: UserDefaults? = UserDefaults(suiteName: GlanceStore.appGroup))
        -> UnitSystem
    {
        defaults?.string(forKey: unitsKey).flatMap(UnitSystem.init(rawValue:)) ?? .aviation
    }
}

/// One line of the nearby aircraft widget.
public struct NearbyGlance: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var type: String?
    /// Meters.
    public var distance: Double
    public var bearing: Double
    /// Meters.
    public var altitude: Double?

    /// How far around the place the widget looks, in meters.
    public static let radius = 50_000.0

    public static func region(around center: Coordinate) -> BoundingBox {
        let latitudeSpan = 2 * radius / 111_000
        let narrowing = max(0.1, cos(center.latitude * .pi / 180))
        return BoundingBox(center: center, latitudeSpan: latitudeSpan, longitudeSpan: latitudeSpan / narrowing)
    }

    /// The nearest airborne aircraft first.
    public static func closest(in states: [AircraftState], to center: Coordinate, limit: Int) -> [NearbyGlance] {
        let nearby = states.filter { !$0.onGround }
            .map { (state: $0, distance: center.distance(to: $0.coordinate)) }
            .filter { $0.distance <= radius }
            .sorted { $0.distance < $1.distance }
        return nearby.prefix(limit).map { item in
            NearbyGlance(
                id: item.state.id.value,
                name: item.state.callsign ?? item.state.aircraft.registration ?? item.state.id.value.uppercased(),
                type: item.state.aircraft.typeCode, distance: item.distance,
                bearing: center.bearing(to: item.state.coordinate), altitude: item.state.altitude)
        }
    }
}
