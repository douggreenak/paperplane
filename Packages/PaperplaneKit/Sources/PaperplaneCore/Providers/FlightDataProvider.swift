import Foundation

public struct ProviderID: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let openSky = ProviderID(rawValue: "opensky")
    public static let adsbLol = ProviderID(rawValue: "adsb.lol")
    public static let merged = ProviderID(rawValue: "merged")
    public static let receiver = ProviderID(rawValue: "receiver")
    public static let mock = ProviderID(rawValue: "mock")
}

/// A worldwide lookup by identity rather than by place.
public enum AircraftQuery: Hashable, Sendable {
    case callsign(String)
    case registration(String)
    case type(String)
    case squawk(String)
}

/// The answer to a region query.
public struct AircraftSnapshot: Sendable {
    public var aircraft: [AircraftState]
    public var fetchedAt: Date
    /// False when the provider could only cover part of the requested region.
    public var isComplete: Bool
    /// Providers that failed while others answered.
    public var failures: [ProviderID: String]

    public init(
        aircraft: [AircraftState],
        fetchedAt: Date,
        isComplete: Bool = true,
        failures: [ProviderID: String] = [:]
    ) {
        self.aircraft = aircraft
        self.fetchedAt = fetchedAt
        self.isComplete = isComplete
        self.failures = failures
    }
}

public protocol FlightDataProvider: Sendable {
    var id: ProviderID { get }

    func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot

    /// Nil when the aircraft isn't currently being received.
    func state(of icao24: ICAO24) async throws -> AircraftState?

    /// Airborne or recently seen aircraft matching the query. Empty when the provider can't search.
    func search(_ query: AircraftQuery) async throws -> [AircraftState]

    /// The path flown so far. Nil when the provider has no history for this aircraft.
    func track(of icao24: ICAO24) async throws -> Track?

    /// Polls a region until the consuming task is cancelled. Errors are delivered and polling continues.
    func updates(
        in region: BoundingBox,
        every interval: TimeInterval,
        clock: any TimeSource
    ) -> AsyncStream<Result<AircraftSnapshot, any Error>>
}

extension FlightDataProvider {
    public func search(_ query: AircraftQuery) async throws -> [AircraftState] { [] }

    public func track(of icao24: ICAO24) async throws -> Track? { nil }

    public func updates(
        in region: BoundingBox,
        every interval: TimeInterval,
        clock: any TimeSource = SystemTimeSource()
    ) -> AsyncStream<Result<AircraftSnapshot, any Error>> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                while !Task.isCancelled {
                    do {
                        continuation.yield(.success(try await snapshot(in: region)))
                    } catch is CancellationError {
                        break
                    } catch {
                        continuation.yield(.failure(error))
                    }
                    do {
                        try await clock.sleep(for: interval)
                    } catch {
                        break
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
