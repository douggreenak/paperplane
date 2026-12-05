import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Header names are lowercased.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, new in new })
        self.body = body
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.invalidResponse }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headers["\(key)"] = "\(value)"
        }
        return HTTPResponse(status: http.statusCode, headers: headers, body: data)
    }
}

public enum HTTPError: Error, Equatable, Sendable {
    case invalidResponse
    case status(Int)
    /// The server (or the local budget) asked us to stop. `retryAfter` is in seconds when known.
    case rateLimited(retryAfter: TimeInterval?)
}

public struct RetryPolicy: Sendable {
    public var maximumAttempts: Int
    public var baseDelay: TimeInterval
    /// A `Retry-After` longer than this fails immediately instead of blocking the caller.
    public var maximumDelay: TimeInterval

    public init(maximumAttempts: Int = 3, baseDelay: TimeInterval = 1, maximumDelay: TimeInterval = 10) {
        self.maximumAttempts = maximumAttempts
        self.baseDelay = baseDelay
        self.maximumDelay = maximumDelay
    }

    func backoff(afterAttempt attempt: Int) -> TimeInterval {
        min(maximumDelay, baseDelay * pow(2, Double(attempt - 1)))
    }
}

/// GET client with caching, rate limiting, retry and backoff. Use one instance per provider.
public actor HTTPClient {
    private let transport: any HTTPTransport
    private let limiter: RateLimiter
    private let retry: RetryPolicy
    private let cacheTTL: TimeInterval
    private let clock: any TimeSource
    private let userAgent: String
    private let timeout: TimeInterval
    private var cache: [URL: (expires: Date, response: HTTPResponse)] = [:]
    private var inFlight: [URL: Task<HTTPResponse, any Error>] = [:]
    private var blockedUntil: Date?

    public init(
        transport: any HTTPTransport = URLSessionTransport(),
        limiter: RateLimiter,
        retry: RetryPolicy = RetryPolicy(),
        cacheTTL: TimeInterval = 5,
        clock: any TimeSource = SystemTimeSource(),
        userAgent: String = "Paperplane",
        timeout: TimeInterval = 20
    ) {
        self.timeout = timeout
        self.transport = transport
        self.limiter = limiter
        self.retry = retry
        self.cacheTTL = cacheTTL
        self.clock = clock
        self.userAgent = userAgent
    }

    /// Fetches `url`. Identical concurrent requests share one network call.
    /// - Parameter cost: units charged against the rate limiter's daily budget.
    public func get(_ url: URL, cost: Int = 1) async throws -> HTTPResponse {
        let now = clock.now()
        cache = cache.filter { $0.value.expires > now }
        if let hit = cache[url] { return hit.response }
        if let running = inFlight[url] { return try await running.value }

        let task = Task { try await self.fetch(url, cost: cost) }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        let response = try await task.value
        if cacheTTL > 0 {
            cache[url] = (clock.now().addingTimeInterval(cacheTTL), response)
        }
        return response
    }

    private func fetch(_ url: URL, cost: Int) async throws -> HTTPResponse {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        var attempt = 0
        while true {
            attempt += 1
            if let blockedUntil, blockedUntil > clock.now() {
                throw HTTPError.rateLimited(retryAfter: blockedUntil.timeIntervalSince(clock.now()))
            }
            try await limiter.acquire(cost: cost)

            let delay: TimeInterval
            do {
                let response = try await transport.send(request)
                switch response.status {
                case 200..<300:
                    return response
                case 429:
                    let retryAfter = Self.retryAfter(response.headers)
                    if let retryAfter, retryAfter > retry.maximumDelay {
                        blockedUntil = clock.now().addingTimeInterval(retryAfter)
                        throw HTTPError.rateLimited(retryAfter: retryAfter)
                    }
                    guard attempt < retry.maximumAttempts else { throw HTTPError.rateLimited(retryAfter: retryAfter) }
                    delay = retryAfter ?? retry.backoff(afterAttempt: attempt)
                case 500..<600:
                    guard attempt < retry.maximumAttempts else { throw HTTPError.status(response.status) }
                    delay = retry.backoff(afterAttempt: attempt)
                default:
                    throw HTTPError.status(response.status)
                }
            } catch let error as URLError where Self.isTransient(error) {
                guard attempt < retry.maximumAttempts else { throw error }
                delay = retry.backoff(afterAttempt: attempt)
            }
            try await clock.sleep(for: delay)
        }
    }

    static func retryAfter(_ headers: [String: String]) -> TimeInterval? {
        (headers["retry-after"] ?? headers["x-rate-limit-retry-after-seconds"]).flatMap(TimeInterval.init)
    }

    private static func isTransient(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed: true
        default: false
        }
    }
}
