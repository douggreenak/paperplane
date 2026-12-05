import Foundation

/// Traffic that doesn't come from the ADS-B feeds.
public enum OtherTrafficKind: String, CaseIterable, Sendable {
    /// Gliders, paragliders and other aircraft heard by the Open Glider Network.
    case gliders
    /// Ships. Finnish waters and the Baltic nearby only.
    case ships
    /// The crewed space stations.
    case satellites
}

public struct OtherContact: Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: OtherTrafficKind
    /// Such as `Paraglider` or `International Space Station`.
    public var name: String
    public var coordinate: Coordinate
    /// Degrees clockwise from true north.
    public var course: Double?
    /// Meters per second.
    public var speed: Double?
    /// Meters.
    public var altitude: Double?
    public var time: Date

    public init(
        id: String, kind: OtherTrafficKind, name: String, coordinate: Coordinate, course: Double? = nil,
        speed: Double? = nil, altitude: Double? = nil, time: Date
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.coordinate = coordinate
        self.course = course
        self.speed = speed
        self.altitude = altitude
        self.time = time
    }
}

public protocol OtherTrafficSource: Sendable {
    /// Satellites are returned wherever they are; the other kinds only inside the region.
    func contacts(_ kind: OtherTrafficKind, in region: BoundingBox) async throws -> [OtherContact]
}

extension BoundingBox {
    /// Where the open ship feed has anything to show.
    public var hasShipCoverage: Bool {
        intersects(BoundingBox(south: 57, west: 16, north: 67, east: 32))
    }
}

/// The Open Glider Network, Fintraffic's open ship data and CelesTrak's orbits.
public struct PublicOtherTraffic: OtherTrafficSource {
    /// One for the whole app, so that there is only ever one glider connection.
    public static let shared = PublicOtherTraffic()

    #if canImport(Network)
        private let gliders = OGNFeed()
    #endif
    private let ships = HTTPClient(limiter: RateLimiter(minimumInterval: 2), cacheTTL: 20)
    /// CelesTrak asks clients not to fetch the same orbits more than every two hours.
    private let orbits = HTTPClient(limiter: RateLimiter(minimumInterval: 60), cacheTTL: 6 * 3600)

    public init() {}

    public func contacts(_ kind: OtherTrafficKind, in region: BoundingBox) async throws -> [OtherContact] {
        switch kind {
        case .gliders:
            #if canImport(Network)
                return try await gliders.contacts(near: region.center, radius: region.enclosingRadius)
                    .filter { region.contains($0.coordinate) }
            #else
                return []
            #endif
        case .ships:
            guard region.hasShipCoverage else { return [] }
            let url = ShipData.url(center: region.center, radius: region.enclosingRadius, now: .now)
            return try ShipData.decode(try await ships.get(url).body).filter { region.contains($0.coordinate) }
        case .satellites:
            let url = URL(string: "https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=json")!
            let now = Date.now
            return try Orbit.decode(try await orbits.get(url).body).compactMap { $0.contact(at: now) }
        }
    }
}

/// Fixed contacts for demo mode and tests.
public struct MockOtherTraffic: OtherTrafficSource {
    private let center: Coordinate

    public init(center: Coordinate = Coordinate(latitude: 61.17, longitude: -149.99)) {
        self.center = center
    }

    public func contacts(_ kind: OtherTrafficKind, in region: BoundingBox) async throws -> [OtherContact] {
        let (name, north, east, altitude): (String, Double, Double, Double?) =
            switch kind {
            case .gliders: ("Demo glider", 0.7, -0.9, 1500)
            case .ships: ("Demo ship", -0.5, -1.2, nil)
            case .satellites: ("Demo space station", 1.1, 0.4, 420_000)
            }
        return [
            OtherContact(
                id: "demo-\(kind.rawValue)", kind: kind, name: name,
                coordinate: Coordinate(latitude: center.latitude + north, longitude: center.longitude + east),
                course: 90, speed: 25, altitude: altitude, time: .now)
        ]
    }
}
