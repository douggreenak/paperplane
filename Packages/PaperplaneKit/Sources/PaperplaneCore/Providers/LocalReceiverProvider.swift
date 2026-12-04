import Foundation

/// Your own ADS-B receiver: the `aircraft.json` that readsb, dump1090 and tar1090 serve on the local network.
/// It has no request limits, but only knows what its antenna hears.
public struct LocalReceiverProvider: FlightDataProvider {
    public let id = ProviderID.receiver
    private let url: URL
    private let client: HTTPClient

    public init(url: URL, client: HTTPClient? = nil) {
        self.url = url
        // Fail fast: a receiver that's off must not hold up the other feeds.
        self.client =
            client
            ?? HTTPClient(
                limiter: RateLimiter(minimumInterval: 1), retry: RetryPolicy(maximumAttempts: 1), cacheTTL: 2,
                timeout: 4)
    }

    /// Accepts a bare host such as `192.168.1.20` or `pi.local:8080`, or a full address of the JSON file.
    public static func url(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), ["http", "https"].contains(parts.scheme?.lowercased()),
            parts.host?.isEmpty == false, parts.user == nil
        else { return nil }
        if !parts.path.hasSuffix(".json") {
            let base = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
            parts.path = base + "/data/aircraft.json"
        }
        return parts.url
    }

    private func all() async throws -> (time: Date, states: [AircraftState]) {
        try ReadsbProvider.decode(try await client.get(url).body, source: id)
    }

    public func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot {
        let heard = try await all()
        // Never "complete": a single antenna can't speak for a whole region.
        return AircraftSnapshot(
            aircraft: heard.states.filter { region.contains($0.coordinate) }, fetchedAt: heard.time,
            isComplete: false)
    }

    public func state(of icao24: ICAO24) async throws -> AircraftState? {
        try await all().states.first { $0.id == icao24 }
    }

    public func search(_ query: AircraftQuery) async throws -> [AircraftState] {
        func same(_ a: String?, _ b: String) -> Bool { a?.caseInsensitiveCompare(b) == .orderedSame }
        return try await all().states.filter {
            switch query {
            case .callsign(let value): same($0.callsign, value)
            case .registration(let value): same($0.aircraft.registration, value)
            case .type(let value): same($0.aircraft.typeCode, value)
            case .squawk(let value): $0.squawk == value
            }
        }
    }
}
