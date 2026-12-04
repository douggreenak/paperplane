import Foundation

/// Anonymous access to the OpenSky Network `/states/all` endpoint.
public struct OpenSkyProvider: FlightDataProvider {
    public let id = ProviderID.openSky
    private let client: HTTPClient
    private let baseURL = URL(string: "https://opensky-network.org/api/states/all")!

    public init(client: HTTPClient) {
        self.client = client
    }

    public init() {
        // Anonymous users get 400 credits a day at 10 second resolution.
        self.init(
            client: HTTPClient(
                limiter: RateLimiter(minimumInterval: 5, dailyBudget: 400),
                cacheTTL: 10
            )
        )
    }

    public func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot {
        var states: [AircraftState] = []
        var fetchedAt = Date.distantPast
        for box in region.splitAtAntimeridian {
            let url = baseURL.appending(queryItems: [
                URLQueryItem(name: "lamin", value: Self.format(box.south)),
                URLQueryItem(name: "lomin", value: Self.format(box.west)),
                URLQueryItem(name: "lamax", value: Self.format(box.north)),
                URLQueryItem(name: "lomax", value: Self.format(box.east)),
                URLQueryItem(name: "extended", value: "1"),
            ])
            let response = try await client.get(url, cost: Self.creditCost(of: box))
            let decoded = try Self.decode(response.body)
            states += decoded.states
            fetchedAt = max(fetchedAt, decoded.time)
        }
        return AircraftSnapshot(aircraft: states, fetchedAt: fetchedAt)
    }

    public func state(of icao24: ICAO24) async throws -> AircraftState? {
        let url = baseURL.appending(queryItems: [
            URLQueryItem(name: "icao24", value: icao24.value),
            URLQueryItem(name: "extended", value: "1"),
        ])
        return try Self.decode(try await client.get(url, cost: 4).body).states.first
    }

    public func track(of icao24: ICAO24) async throws -> Track? {
        let url = URL(string: "https://opensky-network.org/api/tracks/all")!.appending(queryItems: [
            URLQueryItem(name: "icao24", value: icao24.value),
            URLQueryItem(name: "time", value: "0"),
        ])
        do {
            return try Self.decodeTrack(try await client.get(url, cost: 4).body, icao24: icao24)
        } catch HTTPError.status(404) {
            return nil
        }
    }

    static func decodeTrack(_ data: Data, icao24: ICAO24) throws -> Track {
        struct Response: Decodable { var path: [Waypoint]? }
        struct Waypoint: Decodable {
            var point: TrackPoint?
            init(from decoder: any Decoder) throws {
                var c = try decoder.unkeyedContainer()
                let time = try c.decode(TimeInterval.self)
                let latitude = try c.decodeIfPresent(Double.self)
                let longitude = try c.decodeIfPresent(Double.self)
                let altitude = try c.decodeIfPresent(Double.self)
                guard let latitude, let longitude else { return }
                point = TrackPoint(
                    time: Date(timeIntervalSince1970: time),
                    coordinate: Coordinate(latitude: latitude, longitude: longitude),
                    altitude: altitude
                )
            }
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return Track(icao24: icao24, points: (response.path ?? []).compactMap(\.point))
    }

    /// Credits charged by OpenSky, based on the area in square degrees.
    static func creditCost(of box: BoundingBox) -> Int {
        switch box.latitudeSpan * box.longitudeSpan {
        case ...25: 1
        case ...100: 2
        case ...400: 3
        default: 4
        }
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }

    static func decode(_ data: Data) throws -> (time: Date, states: [AircraftState]) {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let time = Date(timeIntervalSince1970: response.time)
        return (time, (response.states ?? []).compactMap(\.state))
    }

    private struct Response: Decodable {
        var time: TimeInterval
        var states: [Row]?
    }

    /// OpenSky sends each aircraft as a positional array.
    private struct Row: Decodable {
        var state: AircraftState?

        init(from decoder: any Decoder) throws {
            var c = try decoder.unkeyedContainer()
            let hex = try c.decode(String.self)
            let callsign = try c.decodeIfPresent(String.self)
            let country = try c.decodeIfPresent(String.self)
            let positionTime = try c.decodeIfPresent(TimeInterval.self)
            let lastContact = try c.decodeIfPresent(TimeInterval.self)
            let longitude = try c.decodeIfPresent(Double.self)
            let latitude = try c.decodeIfPresent(Double.self)
            let baroAltitude = try c.decodeIfPresent(Double.self)
            let onGround = try c.decodeIfPresent(Bool.self) ?? false
            let velocity = try c.decodeIfPresent(Double.self)
            let track = try c.decodeIfPresent(Double.self)
            let verticalRate = try c.decodeIfPresent(Double.self)
            _ = try c.decodeIfPresent([Int].self)  // sensor ids
            let geoAltitude = try c.decodeIfPresent(Double.self)
            let squawk = try c.decodeIfPresent(String.self)
            _ = try c.decodeIfPresent(Bool.self)  // special purpose indicator
            _ = try c.decodeIfPresent(Int.self)  // position source
            let category = c.isAtEnd ? nil : try c.decodeIfPresent(Int.self)

            guard let icao24 = ICAO24(hex), let latitude, let longitude,
                let time = positionTime ?? lastContact
            else { return }

            state = AircraftState(
                aircraft: Aircraft(icao24: icao24, category: Self.category(category)),
                callsign: callsign?.nonBlank,
                coordinate: Coordinate(latitude: latitude, longitude: longitude),
                altitude: onGround ? nil : baroAltitude ?? geoAltitude,
                groundSpeed: velocity,
                track: track,
                verticalRate: verticalRate,
                onGround: onGround,
                squawk: squawk?.nonBlank,
                originCountry: country?.nonBlank,
                positionTime: Date(timeIntervalSince1970: time),
                source: .openSky
            )
        }

        private static func category(_ raw: Int?) -> AircraftCategory {
            switch raw {
            case 2: .light
            case 3: .small
            case 4, 5: .large
            case 6: .heavy
            case 7: .highPerformance
            case 8: .rotorcraft
            case 9: .glider
            case 10: .lighterThanAir
            case 14: .unmanned
            case 16, 17: .surfaceVehicle
            default: .unknown
            }
        }
    }
}

extension String {
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
