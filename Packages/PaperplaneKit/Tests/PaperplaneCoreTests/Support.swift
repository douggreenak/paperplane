import Foundation
import Synchronization

@testable import PaperplaneCore

/// Time that only moves when slept on.
final class FakeClock: TimeSource {
    private let state = Mutex<(now: Date, sleeps: [TimeInterval])>((Date(timeIntervalSince1970: 1_000_000), []))

    func now() -> Date { state.withLock { $0.now } }
    var sleeps: [TimeInterval] { state.withLock { $0.sleeps } }

    func advance(_ seconds: TimeInterval) {
        state.withLock { $0.now += seconds }
    }

    func sleep(for seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        state.withLock {
            $0.now += seconds
            $0.sleeps.append(seconds)
        }
    }
}

/// Replays queued responses and records the requested URLs. The last response repeats.
final class StubTransport: HTTPTransport {
    private let state: Mutex<(queue: [HTTPResponse], urls: [URL])>

    init(_ responses: [HTTPResponse]) {
        state = Mutex((responses, []))
    }

    var urls: [URL] { state.withLock { $0.urls } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        state.withLock {
            $0.urls.append(request.url!)
            return $0.queue.count > 1 ? $0.queue.removeFirst() : $0.queue[0]
        }
    }
}

func fixture(_ name: String) throws -> Data {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try Data(contentsOf: url)
}

func client(_ transport: StubTransport, clock: FakeClock = FakeClock(), cacheTTL: TimeInterval = 0) -> HTTPClient {
    HTTPClient(
        transport: transport,
        limiter: RateLimiter(minimumInterval: 0, clock: clock),
        cacheTTL: cacheTTL,
        clock: clock
    )
}

func sample(
    _ hex: String = "abc123",
    at time: TimeInterval = 0,
    callsign: String? = nil,
    altitude: Double? = nil
) -> AircraftState {
    AircraftState(
        aircraft: Aircraft(icao24: ICAO24(hex)!),
        callsign: callsign,
        coordinate: Coordinate(latitude: 0, longitude: 0),
        altitude: altitude,
        groundSpeed: 100,
        track: 90,
        positionTime: Date(timeIntervalSince1970: time),
        source: .mock
    )
}
