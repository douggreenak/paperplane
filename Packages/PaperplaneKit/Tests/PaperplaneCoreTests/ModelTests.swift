import Foundation
import Testing

@testable import PaperplaneCore

struct ModelTests {
    @Test func icao24Validation() {
        #expect(ICAO24("A1B2C3")?.value == "a1b2c3")
        #expect(ICAO24("~29a1f0") != nil)
        #expect(ICAO24("xyz123") == nil)
        #expect(ICAO24("abc") == nil)
    }

    @Test func stateRoundTripsThroughCodable() throws {
        let state = sample(callsign: "ASA65", altitude: 1000)
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(AircraftState.self, from: data) == state)
    }

    @Test func projectionMovesAlongTrackAndIsCapped() {
        let state = sample()
        let after10 = state.projectedCoordinate(at: Date(timeIntervalSince1970: 10))
        #expect(abs(state.coordinate.distance(to: after10) - 1000) < 0.5)
        #expect(after10.longitude > 0)
        let stale = state.projectedCoordinate(at: Date(timeIntervalSince1970: 10_000))
        #expect(abs(state.coordinate.distance(to: stale) - 6000) < 1)
    }

    @Test func mergePrefersNewerAndFillsGaps() {
        let old = sample(at: 0, callsign: "OLD1", altitude: 500)
        let new = sample(at: 5)
        let merged = old.merged(with: new)
        #expect(merged.positionTime == new.positionTime)
        #expect(merged.callsign == "OLD1")
        #expect(merged.altitude == 500)
    }

    @Test func trackIgnoresStalePoints() {
        var track = Track(icao24: ICAO24("abc123")!)
        track.append(sample(at: 5))
        track.append(sample(at: 5))
        track.append(sample(at: 1))
        track.append(sample(at: 9), limit: 1)
        #expect(track.points.map(\.time.timeIntervalSince1970) == [9])
    }

    @Test func boundingBoxAcrossAntimeridian() {
        let box = BoundingBox(center: Coordinate(latitude: 52, longitude: 179), latitudeSpan: 4, longitudeSpan: 6)
        #expect(box.crossesAntimeridian)
        #expect(box.contains(Coordinate(latitude: 52, longitude: -179)))
        #expect(!box.contains(Coordinate(latitude: 52, longitude: 0)))
        #expect(abs(box.center.longitude - 179) < 1e-9)
        #expect(box.splitAtAntimeridian.count == 2)
        #expect(box.enclosingRadius < 400_000)
    }

    @Test func flightDelay() {
        let times = FlightTimes(scheduled: Date(timeIntervalSince1970: 0), estimated: Date(timeIntervalSince1970: 900))
        #expect(times.delay == 900)
        #expect(FlightTimes(scheduled: .now).delay == nil)
    }

    @Test func unitFormatting() {
        #expect(UnitSystem.aviation.altitude(meters: 304.8) == "1,000 ft")
        #expect(UnitSystem.metric.speed(metersPerSecond: 10) == "36 km/h")
    }

    @Test func boxContainmentAndBearing() {
        let outer = BoundingBox(center: Coordinate(latitude: 0, longitude: 180), latitudeSpan: 20, longitudeSpan: 20)
        let inner = outer.scaled(by: 0.5)
        #expect(outer.contains(inner))
        #expect(!inner.contains(outer))
        #expect(BoundingBox.world.contains(outer))
        let origin = Coordinate(latitude: 0, longitude: 0)
        #expect(abs(origin.bearing(to: Coordinate(latitude: 0, longitude: -1)) - 270) < 1e-6)
    }
}
