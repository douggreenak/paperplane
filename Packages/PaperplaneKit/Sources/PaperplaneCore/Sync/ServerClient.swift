import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public enum ServerError: Error, Equatable, Sendable {
    /// The token was refused.
    case unauthorized
    case notFound
    case status(Int)
}

/// Talks to the user's own Paperplane server.
public struct ServerClient: Sendable {
    public let baseURL: URL
    private let token: String
    private let transport: any HTTPTransport

    public init(baseURL: URL, token: String, transport: any HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.token = token
        self.transport = transport
    }

    /// An address as someone types it. A bare host is taken to be `https`.
    public static func address(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty, url.user() == nil, url.query() == nil, url.fragment() == nil
        else { return nil }
        return url
    }

    public func status() async throws -> ServerStatus {
        try await send("GET", "v1/status")
    }

    public func sync(_ request: SyncRequest) async throws -> SyncResponse {
        try await send("POST", "v1/sync", body: try ServerAPI.encoder().encode(request))
    }

    public func observations() async throws -> [FlightObservation] {
        try await send("GET", "v1/observations")
    }

    public func events(after sequence: Int) async throws -> EventPage {
        try await send("GET", "v1/events", query: [URLQueryItem(name: "after", value: String(sequence))])
    }

    public func track(flight id: UUID) async throws -> TrackHistory {
        try await send("GET", "v1/flights/\(id.uuidString)/track")
    }

    public func share(flight id: UUID) async throws -> URL {
        let link: ShareLink = try await send("POST", "v1/flights/\(id.uuidString)/share")
        return baseURL.appending(path: link.path)
    }

    public func stopSharing(flight id: UUID) async throws {
        _ = try await response("DELETE", "v1/flights/\(id.uuidString)/share")
    }

    public func traffic(from: Date, to: Date, in region: BoundingBox) async throws -> HistoryPage {
        let style = Date.ISO8601FormatStyle()
        return try await send(
            "GET", "v1/history",
            query: [
                URLQueryItem(name: "from", value: from.formatted(style)),
                URLQueryItem(name: "to", value: to.formatted(style)),
                URLQueryItem(name: "south", value: String(region.south)),
                URLQueryItem(name: "west", value: String(region.west)),
                URLQueryItem(name: "north", value: String(region.north)),
                URLQueryItem(name: "east", value: String(region.east)),
            ])
    }

    private func send<Value: Decodable>(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil
    ) async throws -> Value {
        try ServerAPI.decoder().decode(
            Value.self, from: try await response(method, path, query: query, body: body).body)
    }

    private func response(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil
    ) async throws -> HTTPResponse {
        var url = baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("Paperplane", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let response = try await transport.send(request)
        switch response.status {
        case 200..<300: return response
        case 401: throw ServerError.unauthorized
        case 404: throw ServerError.notFound
        default: throw ServerError.status(response.status)
        }
    }
}
