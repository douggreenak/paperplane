import Foundation

/// Community feeds that serve readsb's "v2" JSON: adsb.lol and Airplanes.live.
public struct ReadsbProvider: FlightDataProvider {
    public let id: ProviderID
    private let client: HTTPClient
    private let baseURL: URL
    private let pointPath: @Sendable (Coordinate, Int) -> String

    /// Largest query radius the feeds accept, in nautical miles.
    public static let maximumRadius = 250

    init(
        id: ProviderID,
        baseURL: URL,
        client: HTTPClient,
        pointPath: @escaping @Sendable (Coordinate, Int) -> String
    ) {
        self.id = id
        self.baseURL = baseURL
        self.client = client
        self.pointPath = pointPath
    }

    public static func adsbLol(client: HTTPClient? = nil) -> ReadsbProvider {
        ReadsbProvider(
            id: .adsbLol,
            baseURL: URL(string: "https://api.adsb.lol/v2")!,
            // The server advertises 500 requests per 24 hours.
            client: client ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1, dailyBudget: 500)),
            pointPath: { "lat/\(format($0.latitude))/lon/\(format($0.longitude))/dist/\($1)" }
        )
    }

    /// Airplanes.live rejects clients it hasn't approved (HTTP 403), so it isn't enabled by default.
    public static func airplanesLive(client: HTTPClient? = nil) -> ReadsbProvider {
        ReadsbProvider(
            id: .airplanesLive,
            baseURL: URL(string: "https://api.airplanes.live/v2")!,
            client: client ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1)),
            pointPath: { "point/\(format($0.latitude))/\(format($0.longitude))/\($1)" }
        )
    }

    public func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot {
        let needed = Int((region.enclosingRadius / UnitConversion.metersPerNauticalMile).rounded(.up))
        let radius = min(max(needed, 1), Self.maximumRadius)
        let url = baseURL.appending(path: pointPath(region.center, radius))
        let decoded = try Self.decode(try await client.get(url).body, source: id)
        return AircraftSnapshot(
            aircraft: decoded.states.filter { region.contains($0.coordinate) },
            fetchedAt: decoded.time,
            isComplete: needed <= Self.maximumRadius
        )
    }

    public func state(of icao24: ICAO24) async throws -> AircraftState? {
        let url = baseURL.appending(path: "hex/\(icao24.value)")
        return try Self.decode(try await client.get(url).body, source: id).states.first
    }

    public func search(_ query: AircraftQuery) async throws -> [AircraftState] {
        let (kind, value) =
            switch query {
            case .callsign(let value): ("callsign", value)
            case .registration(let value): ("reg", value)
            case .type(let value): ("type", value)
            case .squawk(let value): ("sqk", value)
            }
        // The value becomes a path component, so only identifier characters are allowed through.
        let safe = value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        guard !safe.isEmpty else { return [] }
        let url = baseURL.appending(path: "\(kind)/\(safe)")
        return try Self.decode(try await client.get(url).body, source: id).states
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }

    static func decode(_ data: Data, source: ProviderID) throws -> (time: Date, states: [AircraftState]) {
        let response = try JSONDecoder().decode(Response.self, from: data)
        // `now` is milliseconds on these APIs and seconds in raw readsb output.
        let seconds = response.now > 100_000_000_000 ? response.now / 1000 : response.now
        let time = Date(timeIntervalSince1970: seconds)
        return (time, (response.ac ?? response.aircraft ?? []).compactMap { $0.state(at: time, source: source) })
    }

    private struct Response: Decodable {
        var now: Double
        var ac: [Entry]?
        /// The key in the file a receiver writes.
        var aircraft: [Entry]?
    }

    private enum Altitude: Decodable {
        case ground
        case feet(Double)

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let feet = try? c.decode(Double.self) {
                self = .feet(feet)
            } else if try c.decode(String.self) == "ground" {
                self = .ground
            } else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown altitude")
            }
        }
    }

    private struct Entry: Decodable {
        var hex: String
        var flight: String?
        var r: String?
        var t: String?
        var category: String?
        var alt_baro: Altitude?
        var alt_geom: Double?
        var gs: Double?
        var track: Double?
        var true_heading: Double?
        var baro_rate: Double?
        var geom_rate: Double?
        var squawk: String?
        var lat: Double?
        var lon: Double?
        var seen_pos: Double?
        var dbFlags: Int?

        func state(at time: Date, source: ProviderID) -> AircraftState? {
            guard let icao24 = ICAO24(hex), let lat, let lon else { return nil }
            var onGround = false
            var feet = alt_geom
            switch alt_baro {
            case .ground:
                onGround = true
                feet = nil
            case .feet(let value):
                feet = value
            case nil:
                break
            }
            return AircraftState(
                aircraft: Aircraft(
                    icao24: icao24,
                    registration: r?.nonBlank,
                    typeCode: t?.nonBlank,
                    category: Self.category(category),
                    // Bit 0 of the readsb database flags. Absent means unflagged.
                    isMilitary: (dbFlags ?? 0) & 1 == 1
                ),
                callsign: flight?.nonBlank,
                coordinate: Coordinate(latitude: lat, longitude: lon),
                altitude: feet.map { $0 * UnitConversion.metersPerFoot },
                groundSpeed: gs.map { $0 * UnitConversion.metersPerSecondPerKnot },
                track: track ?? true_heading,
                verticalRate: (baro_rate ?? geom_rate).map { $0 * UnitConversion.metersPerSecondPerFootPerMinute },
                onGround: onGround,
                squawk: squawk?.nonBlank,
                positionTime: time.addingTimeInterval(-(seen_pos ?? 0)),
                source: source
            )
        }

        /// ADS-B emitter category codes.
        private static func category(_ raw: String?) -> AircraftCategory {
            switch raw {
            case "A1": .light
            case "A2": .small
            case "A3", "A4": .large
            case "A5": .heavy
            case "A6": .highPerformance
            case "A7": .rotorcraft
            case "B1": .glider
            case "B2": .lighterThanAir
            case "B6": .unmanned
            case "C1", "C2": .surfaceVehicle
            default: .unknown
            }
        }
    }
}
