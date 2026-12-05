import Foundation
import Testing

@testable import PaperplaneCore

struct NearbyGlanceTests {
    private let center = Coordinate(latitude: 61, longitude: -150)

    private func state(_ hex: String, north: Double, onGround: Bool = false, callsign: String? = nil) -> AircraftState {
        AircraftState(
            aircraft: Aircraft(icao24: ICAO24(hex)!), callsign: callsign,
            coordinate: Coordinate(latitude: 61 + north, longitude: -150), onGround: onGround,
            positionTime: .now, source: .mock)
    }

    @Test func listsAirborneAircraftNearestFirstWithinTheRadius() {
        let states = [
            state("000001", north: 0.3, callsign: "FAR1"), state("000002", north: 0.1),
            state("000003", north: 0.05, onGround: true), state("000004", north: 2),
        ]
        let nearby = NearbyGlance.closest(in: states, to: center, limit: 8)
        #expect(nearby.map(\.name) == ["000002", "FAR1"])
        #expect(nearby[0].distance < nearby[1].distance)
        #expect(NearbyGlance.closest(in: states, to: center, limit: 1).count == 1)
    }

    @Test func regionCoversTheRadius() {
        let region = NearbyGlance.region(around: center)
        #expect(center.distance(to: Coordinate(latitude: region.north, longitude: -150)) >= 49_900)
        #expect(center.distance(to: Coordinate(latitude: 61, longitude: region.east)) >= 49_000)
    }

    @Test func placeAndUnitsRoundTrip() throws {
        let defaults = try #require(UserDefaults(suiteName: "nearby-tests-\(UUID().uuidString)"))
        #expect(NearbyPlace.load(from: defaults) == nil)
        #expect(NearbyPlace.units(from: defaults) == .aviation)
        NearbyPlace.save(center, to: defaults)
        NearbyPlace.saveUnits(.metric, to: defaults)
        #expect(NearbyPlace.load(from: defaults) == center)
        #expect(NearbyPlace.units(from: defaults) == .metric)
    }

    @Test func distanceFollowsTheUnitSystem() {
        #expect(UnitSystem.metric.distance(meters: 5000) == "5 km")
        #expect(UnitSystem.aviation.distance(meters: 18_520) == "10 nm")
    }
}
