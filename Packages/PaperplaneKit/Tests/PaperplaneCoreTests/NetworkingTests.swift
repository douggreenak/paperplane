import Foundation
import Testing

@testable import PaperplaneCore

struct NetworkingTests {
    let url = URL(string: "https://example.test/a")!

    @Test func retriesServerErrorsWithExponentialBackoff() async throws {
        let clock = FakeClock()
        let transport = StubTransport([HTTPResponse(status: 503), HTTPResponse(status: 502), HTTPResponse(status: 200)])
        let response = try await client(transport, clock: clock).get(url)
        #expect(response.status == 200)
        #expect(clock.sleeps == [1, 2])
    }

    @Test func doesNotRetryClientErrors() async {
        let transport = StubTransport([HTTPResponse(status: 403)])
        await #expect(throws: HTTPError.status(403)) { try await client(transport).get(url) }
        #expect(transport.urls.count == 1)
    }

    @Test func longRetryAfterBlocksFurtherRequests() async {
        let transport = StubTransport([HTTPResponse(status: 429, headers: ["X-Rate-Limit-Retry-After-Seconds": "3600"])]
        )
        let client = client(transport)
        await #expect(throws: HTTPError.rateLimited(retryAfter: 3600)) { try await client.get(url) }
        await #expect(throws: HTTPError.self) { try await client.get(url) }
        #expect(transport.urls.count == 1)
    }

    @Test func cachesWithinTTL() async throws {
        let clock = FakeClock()
        let transport = StubTransport([HTTPResponse(status: 200)])
        let client = client(transport, clock: clock, cacheTTL: 5)
        _ = try await client.get(url)
        _ = try await client.get(url)
        #expect(transport.urls.count == 1)
        clock.advance(6)
        _ = try await client.get(url)
        #expect(transport.urls.count == 2)
    }

    @Test func limiterSpacesRequestsAndEnforcesBudget() async throws {
        let clock = FakeClock()
        let limiter = RateLimiter(minimumInterval: 10, dailyBudget: 5, clock: clock)
        try await limiter.acquire(cost: 4)
        try await limiter.acquire()
        #expect(clock.sleeps == [10])
        await #expect(throws: HTTPError.self) { try await limiter.acquire() }
        clock.advance(86_400)
        try await limiter.acquire()
        #expect(await limiter.remainingBudget == 4)
    }
}
