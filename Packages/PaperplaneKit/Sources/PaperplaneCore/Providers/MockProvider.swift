import Foundation

/// Deterministic moving traffic for previews, tests and offline development.
public struct MockProvider: FlightDataProvider {
    public let id = ProviderID.mock
    private let seeds: [AircraftState]
    private let clock: any TimeSource

    public init(
        count: Int = 60, center: Coordinate = Coordinate(latitude: 61.17, longitude: -149.99),
        clock: any TimeSource = SystemTimeSource()
    ) {
        self.clock = clock
        let start = clock.now()
        let types = ["B738", "B77W", "A320", "DH8D", "C208", "B748"]
        seeds = (0..<count).map { i in
            // Golden-angle spiral: evenly spread without randomness.
            let bearing = Double(i) * 137.508
            let distance = 20_000 * sqrt(Double(i + 1))
            return AircraftState(
                aircraft: Aircraft(
                    icao24: ICAO24(String(format: "f%05x", i))!,
                    registration: "N\(100 + i)PP",
                    typeCode: types[i % types.count],
                    category: i % types.count == 4 ? .light : .large
                ),
                callsign: "PPL\(100 + i)",
                coordinate: center.moved(by: distance, bearing: bearing),
                altitude: 1_500 + Double(i % 20) * 500,
                groundSpeed: 90 + Double(i % 15) * 10,
                track: (bearing + 90).truncatingRemainder(dividingBy: 360),
                verticalRate: 0,
                // One simulated radio failure, so the emergency display can be exercised.
                squawk: i == 7 ? "7600" : "1200",
                positionTime: start,
                source: .mock
            )
        }
    }

    public func snapshot(in region: BoundingBox) async throws -> AircraftSnapshot {
        let now = clock.now()
        return AircraftSnapshot(
            aircraft: seeds.map { advance($0, to: now) }.filter { region.contains($0.coordinate) },
            fetchedAt: now
        )
    }

    public func state(of icao24: ICAO24) async throws -> AircraftState? {
        seeds.first { $0.id == icao24 }.map { advance($0, to: clock.now()) }
    }

    public func search(_ query: AircraftQuery) async throws -> [AircraftState] {
        let now = clock.now()
        return seeds.filter { seed in
            switch query {
            case .callsign(let value): seed.callsign == value.uppercased()
            case .registration(let value): seed.aircraft.registration == value.uppercased()
            case .type(let value): seed.aircraft.typeCode == value.uppercased()
            case .squawk(let value): seed.squawk == value
            }
        }.map { advance($0, to: now) }
    }

    /// Twenty minutes of straight flight leading to the current position.
    public func track(of icao24: ICAO24) async throws -> Track? {
        guard let state = try await state(of: icao24), let speed = state.groundSpeed, let heading = state.track
        else { return nil }
        let points = (0...20).reversed().map { minutes in
            let seconds = Double(minutes) * 60
            return TrackPoint(
                time: state.positionTime.addingTimeInterval(-seconds),
                coordinate: state.coordinate.moved(by: speed * seconds, bearing: heading + 180),
                altitude: state.altitude.map { max(0, $0 - seconds) },
                groundSpeed: speed
            )
        }
        return Track(icao24: icao24, points: points)
    }

    private func advance(_ seed: AircraftState, to date: Date) -> AircraftState {
        var state = seed
        state.coordinate = seed.projectedCoordinate(at: date, maximumAge: .infinity)
        state.positionTime = date
        return state
    }
}
