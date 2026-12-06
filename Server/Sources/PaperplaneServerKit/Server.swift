import Foundation
import Hummingbird
import PaperplaneCore

/// Everything under `/v1` needs the token.
struct RequireToken<Context: RequestContext>: RouterMiddleware {
    let token: String

    func handle(
        _ request: Request, context: Context, next: (Request, Context) async throws -> Response
    ) async throws -> Response {
        let given = request.headers[.authorization] ?? ""
        guard given.hasPrefix("Bearer "), Secret.matches(String(given.dropFirst(7)), token) else {
            return Response(status: .unauthorized, headers: [.wwwAuthenticate: "Bearer"])
        }
        return try await next(request, context)
    }
}

public struct Server: Sendable {
    static let largestRequest = 4_000_000

    let store: Store
    let history: History
    let poller: Poller
    let token: String
    let recordsTraffic: Bool
    let started = Date.now

    public init(store: Store, history: History, poller: Poller, token: String, recordsTraffic: Bool) {
        self.store = store
        self.history = history
        self.poller = poller
        self.token = token
        self.recordsTraffic = recordsTraffic
    }

    private static func json(_ value: some Encodable) throws -> Response {
        Response(
            status: .ok, headers: [.contentType: "application/json", .cacheControl: "no-store"],
            body: .init(byteBuffer: ByteBuffer(bytes: try ServerAPI.encoder().encode(value))))
    }

    private static func flightID(_ context: some RequestContext) throws -> UUID {
        guard let id = context.parameters.get("id").flatMap(UUID.init(uuidString:)) else {
            throw Hummingbird.HTTPError(.badRequest, message: "Not a flight id")
        }
        return id
    }

    private func status() async -> ServerStatus {
        ServerStatus(
            apiVersion: ServerAPI.version, serverID: await store.serverID(), started: started,
            flights: await store.liveFlights().count, lastCheck: await poller.lastCheck,
            lastError: await poller.lastError, recordsTraffic: recordsTraffic, historyBytes: await history.size(),
            accuracy: await store.accuracy())
    }

    public func router() -> Router<BasicRequestContext> {
        let router = Router()
        router.get("health") { _, _ in "ok" }

        // The one page anyone with the link can see.
        router.get("s/{token}") { _, context -> Response in
            let token = context.parameters.get("token") ?? ""
            let now = Date.now
            guard let shared = await store.shared(token, now: now) else {
                throw Hummingbird.HTTPError(.notFound, message: "This link has expired or been turned off.")
            }
            let page = SharePage.html(shared.flight, observation: shared.observation, now: now)
            var headers: HTTPFields = [.contentType: "text/html; charset=utf-8", .cacheControl: "no-store"]
            headers[.contentSecurityPolicy] = "default-src 'none'; style-src 'unsafe-inline'"
            headers[.init("Referrer-Policy")!] = "no-referrer"
            headers[.init("X-Robots-Tag")!] = "noindex, nofollow"
            return Response(status: .ok, headers: headers, body: .init(byteBuffer: ByteBuffer(string: page)))
        }

        let api = router.group("v1").add(middleware: RequireToken(token: token))

        api.get("status") { _, _ in try Self.json(await status()) }

        api.get("metrics") { _, _ -> String in
            let current = await status()
            let age = current.lastCheck.map { Int(Date.now.timeIntervalSince($0)) } ?? -1
            return """
                paperplane_flights \(current.flights)
                paperplane_history_bytes \(current.historyBytes)
                paperplane_seconds_since_check \(age)
                paperplane_feed_error \(current.lastError == nil ? 0 : 1)
                paperplane_predictions_scored \(current.accuracy.scored)
                paperplane_uptime_seconds \(Int(Date.now.timeIntervalSince(current.started)))

                """
        }

        api.post("sync") { request, _ -> Response in
            let body = try await request.body.collect(upTo: Self.largestRequest)
            let parsed: SyncRequest
            do {
                parsed = try ServerAPI.decoder().decode(SyncRequest.self, from: Data(body.readableBytesView))
            } catch {
                throw Hummingbird.HTTPError(.badRequest, message: "Not a sync request")
            }
            let response = try await store.sync(parsed)
            for record in response.records where record.value == nil {
                await history.forget(flight: record.id)
            }
            return try Self.json(response)
        }

        api.get("observations") { _, _ in try Self.json(await store.observations()) }

        api.get("events") { request, _ -> Response in
            let after = request.uri.queryParameters.get("after").flatMap { Int($0) } ?? 0
            return try Self.json(await store.events(after: after))
        }

        api.get("flights/{id}/track") { _, context -> Response in
            let id = try Self.flightID(context)
            guard await store.flight(id) != nil else { throw Hummingbird.HTTPError(.notFound) }
            return try Self.json(await history.track(flight: id))
        }

        api.post("flights/{id}/share") { _, context -> Response in
            guard let share = try await store.share(try Self.flightID(context), now: .now) else {
                throw Hummingbird.HTTPError(.notFound)
            }
            return try Self.json(ShareLink(path: "s/\(share.token)", expires: share.expires))
        }

        api.delete("flights/{id}/share") { _, context -> HTTPResponse.Status in
            try await store.stopSharing(try Self.flightID(context))
            return .noContent
        }

        api.get("history") { request, _ -> Response in
            let query = request.uri.queryParameters
            let style = Date.ISO8601FormatStyle()
            func date(_ key: String) -> Date? { query.get(key).flatMap { try? style.parse($0) } }
            func degrees(_ key: String) -> Double? { query.get(key).flatMap { Double($0) } }
            guard let from = date("from"), let to = date("to"), from <= to,
                to.timeIntervalSince(from) <= History.longestQuery
            else { throw Hummingbird.HTTPError(.badRequest, message: "from and to must span at most 48 hours") }
            let region = BoundingBox(
                south: degrees("south") ?? -90, west: degrees("west") ?? -180, north: degrees("north") ?? 90,
                east: degrees("east") ?? 180)
            return try Self.json(await history.frames(from: from, to: to, in: region))
        }

        return router
    }

    public func application(host: String, port: Int) -> some ApplicationProtocol {
        Application(router: router(), configuration: .init(address: .hostname(host, port: port)))
    }
}

/// Puts a server together from its configuration.
public enum Launch {
    public static func serve(_ configuration: Configuration, environment: [String: String]) async throws {
        let store = try Store(directory: configuration.dataDirectory)
        let history = try History(
            directory: configuration.dataDirectory, days: configuration.historyDays, limit: configuration.historyLimit)

        let isDemo = environment["PAPERPLANE_DEMO"] == "1"
        var feeds: [any FlightDataProvider] = [ReadsbProvider.adsbLol(), OpenSkyProvider()]
        if let url = LocalReceiverProvider.url(from: environment["PAPERPLANE_RECEIVER"] ?? "") {
            feeds.insert(LocalReceiverProvider(url: url), at: 0)
        }
        let poller = Poller(
            store: store, history: history,
            provider: isDemo ? MockProvider() : MergedProvider(feeds),
            directory: isDemo ? MockRouteDirectory() : ADSBDBDirectory(),
            info: isDemo ? MockAirportInfo() : PublicAirportInfo(),
            recordRegion: configuration.recordRegion, recordInterval: configuration.recordInterval,
            alerts: configuration.alertURL.map { AlertWebhook(url: $0) })

        let token: String
        if let given = configuration.token {
            token = given
        } else {
            let kept = try Secret.token(in: configuration.dataDirectory)
            token = kept.token
            // The token itself stays out of the logs.
            Log.write("The access token is in \(kept.file.path)")
        }
        let server = Server(
            store: store, history: history, poller: poller, token: token,
            recordsTraffic: configuration.recordRegion != nil)
        Log.write("Listening on \(configuration.host):\(configuration.port)")
        let polling = Task { await poller.run() }
        defer { polling.cancel() }
        try await server.application(host: configuration.host, port: configuration.port).runService()
    }
}
