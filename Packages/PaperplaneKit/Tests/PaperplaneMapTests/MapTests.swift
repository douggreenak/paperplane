import Foundation
import PaperplaneCore
import Testing

@testable import PaperplaneMap

private func state(_ i: Int, latitude: Double, longitude: Double, time: TimeInterval = 0) -> AircraftState {
    AircraftState(
        aircraft: Aircraft(icao24: ICAO24(String(format: "%06x", i))!),
        coordinate: Coordinate(latitude: latitude, longitude: longitude),
        positionTime: Date(timeIntervalSince1970: time),
        source: .mock
    )
}

private func total(_ items: [MapItem]) -> Int {
    items.reduce(0) {
        if case .cluster(_, _, let count) = $1 { $0 + count } else { $0 + 1 }
    }
}

struct ClusteringTests {
    let region = BoundingBox(south: 0, west: 0, north: 10, east: 10)

    @Test func smallCountsAreNotClustered() {
        let states = [
            state(1, latitude: 1, longitude: 1), state(2, latitude: 1, longitude: 1),
            state(3, latitude: 50, longitude: 1),
        ]
        #expect(Clustering.items(for: states, in: region).count == 2)
    }

    @Test func clusteringKeepsEveryAircraftAndTheSelection() {
        let states = (0..<10_000).map { state($0, latitude: Double($0 % 100) / 10, longitude: Double($0 / 100) / 10) }
        let selected = states[5].id
        let items = Clustering.items(for: states, in: region, selected: selected)
        #expect(total(items) == 10_000)
        #expect(items.count <= 122)
        #expect(items.contains { $0.id == selected.value })
    }

    @Test func clusterAcrossAntimeridianStaysThere() {
        let box = BoundingBox(south: -5, west: 175, north: 5, east: -175)
        let states = [state(1, latitude: 0, longitude: 179.9), state(2, latitude: 0, longitude: -179.9)]
        let items = Clustering.items(for: states, in: box, limit: 1, divisions: 1)
        guard case .cluster(_, let coordinate, 2) = items.first else {
            Issue.record("expected one cluster, got \(items)")
            return
        }
        #expect(abs(coordinate.longitude) > 179.9)
    }
}

@MainActor
struct LiveMapModelTests {
    let model = LiveMapModel(provider: MockProvider(count: 0), region: .world)

    @Test func redrawsLessOftenWhenZoomedOut() {
        #expect(model.redrawInterval == 5)
        model.updateViewport(BoundingBox(south: 59, west: -154, north: 63, east: -146))
        #expect(model.redrawInterval == 2)
        model.updateViewport(BoundingBox(south: 61, west: -150.5, north: 61.5, east: -149.5))
        #expect(model.redrawInterval == 1)
        model.updateViewport(.world)
        model.isFollowing = true
        #expect(model.redrawInterval == 1)
    }

    @Test func expiresStaleContactsButKeepsSelection() {
        model.apply(
            .success(
                AircraftSnapshot(
                    aircraft: [state(1, latitude: 0, longitude: 0), state(2, latitude: 0, longitude: 0)],
                    fetchedAt: Date(timeIntervalSince1970: 0))))
        model.selection = state(2, latitude: 0, longitude: 0).id
        model.apply(.success(AircraftSnapshot(aircraft: [], fetchedAt: Date(timeIntervalSince1970: 1000))))
        #expect(model.aircraft.keys.map(\.value) == ["000002"])
    }

    @Test func failureKeepsTrafficAndWarns() {
        model.apply(
            .success(
                AircraftSnapshot(
                    aircraft: [state(1, latitude: 0, longitude: 0)], fetchedAt: Date(timeIntervalSince1970: 0))))
        model.apply(.failure(HTTPError.rateLimited(retryAfter: nil)))
        #expect(model.aircraft.count == 1)
        #expect(model.warning?.contains("limit") == true)
    }
}

@MainActor
struct LiveMapFeatureTests {
    private func model() -> LiveMapModel {
        LiveMapModel(
            provider: MockProvider(count: 20),
            region: BoundingBox(
                center: Coordinate(latitude: 61.17, longitude: -149.99), latitudeSpan: 4, longitudeSpan: 8),
            directory: MockRouteDirectory()
        )
    }

    @Test func smallPansKeepTheQueriedRegion() {
        let model = model()
        let queried = model.region
        let nudged = BoundingBox(
            center: Coordinate(latitude: 61.3, longitude: -149.8), latitudeSpan: 4, longitudeSpan: 8)
        model.updateViewport(nudged)
        #expect(model.region == queried)
        model.updateViewport(nudged.scaled(by: 0.25))
        #expect(model.region != queried)
        let far = BoundingBox(center: Coordinate(latitude: 0, longitude: 0), latitudeSpan: 4, longitudeSpan: 8)
        model.updateViewport(far)
        #expect(model.region.contains(far))
    }

    @Test func flightNumberFindsAircraftByCallsign() async throws {
        let found = try await model().searchWorldwide(for: "PP 105")
        #expect(found.map(\.callsign) == ["PPL105"])
    }

    @Test func selectingLoadsRouteAndHistoryThenClears() async throws {
        let model = model()
        let state = try #require(try await model.searchWorldwide(for: "PPL105").first)
        model.focus(on: state)
        await model.loadDetails()
        #expect(model.route?.destination.iata == "SEA")
        #expect((model.selectedTrail?.points.count ?? 0) > 10)
        #expect(model.loadedMatches(for: "ppl105").count == 1)
        model.selection = nil
        #expect(model.route == nil && model.selectedTrail == nil)
    }

    @Test func filterKeepsSelectionVisible() async throws {
        let model = model()
        let results = try await model.nearby(to: Coordinate(latitude: 61.17, longitude: -149.99))
        #expect(results.count > 1)
        #expect(zip(results, results.dropFirst()).allSatisfy { $0.distance <= $1.distance })
        model.selection = results[0].id
        model.filter.callsign = "NOMATCH"
        #expect(model.filtered.map(\.id) == [results[0].id])
    }
}

@MainActor
struct EmergencyAndWatchTests {
    @Test func findsEmergenciesAndWatchedAircraft() async throws {
        let model = LiveMapModel(provider: MockProvider(count: 20), region: .world)
        let found = try await model.worldwideEmergencies()
        #expect(found.map(\.emergency) == [.radioFailure])
        #expect(model.emergencies.isEmpty)
        model.focus(on: found[0])
        #expect(model.emergencies.count == 1)
        let watched = WatchedAircraft(icao24: found[0].id, label: "x")
        #expect(try await model.locate(watched)?.id == found[0].id)
        #expect(try await model.locate(WatchedAircraft(icao24: ICAO24("abcdef")!, label: "y")) == nil)
    }
}

@MainActor
struct LayerModelTests {
    @Test func loadsOnlyWantedLayersAndAsksToZoom() async {
        let near = BoundingBox(
            center: Coordinate(latitude: 61.17, longitude: -149.99), latitudeSpan: 4, longitudeSpan: 8)
        let model = LiveMapModel(provider: MockProvider(count: 1), region: near, layers: MockMapLayers())
        await model.loadLayers(MapLayers(weather: true, hazards: true, airspace: true))
        #expect(!model.stations.isEmpty && model.airspace.count == 2 && model.visibleHazards.count == 1)
        #expect(model.layerWarning == nil)
        await model.loadLayers(MapLayers())
        #expect(model.stations.isEmpty && model.airspace.isEmpty && model.hazards.isEmpty)

        let wide = LiveMapModel(provider: MockProvider(count: 1), region: .world, layers: MockMapLayers())
        await wide.loadLayers(MapLayers(airspace: true))
        #expect(wide.airspace.isEmpty && wide.layerWarning == "Zoom in for airspace")
    }
}

struct PerformanceTests {
    /// The map filters and clusters once a second, so this has to be a small part of a frame budget.
    @Test func clustersTenThousandAircraft() {
        let region = BoundingBox(south: -60, west: -170, north: 70, east: 170)
        let states = (0..<10_000).map { i in
            AircraftState(
                aircraft: Aircraft(icao24: ICAO24(String(format: "%06x", i))!),
                coordinate: Coordinate(latitude: Double(i % 120) - 55, longitude: Double((i * 7) % 330) - 165),
                altitude: 1000, groundSpeed: 200, track: 90, positionTime: .distantPast, source: .mock)
        }
        let clock = ContinuousClock()
        var count = 0
        let elapsed = clock.measure {
            let moved = states.map { state in
                var copy = state
                copy.coordinate = state.projectedCoordinate(at: .now)
                return copy
            }
            count = Clustering.items(for: moved, in: region).count
        }
        print("PERF project+cluster 10k: \(elapsed), \(count) items")
        #expect(count <= 150)
        #expect(elapsed < .seconds(1))
    }
}

@MainActor
struct ReplayTests {
    private func state(_ id: String, at time: Date) -> AircraftState {
        AircraftState(
            aircraft: Aircraft(icao24: ICAO24(id)!), coordinate: Coordinate(latitude: 0, longitude: 0),
            groundSpeed: 100, track: 90, positionTime: time, source: .mock)
    }

    @Test func recorderKeepsARecentWindowAndAdvancesPositions() {
        var recorder = TrafficRecorder(duration: 100, limit: 3)
        let start = Date(timeIntervalSince1970: 1000)
        recorder.record([state("000001", at: start)], at: start)
        #expect(recorder.span == nil)
        recorder.record([], at: start)
        #expect(recorder.frames.count == 1)
        for offset in [20.0, 40, 60] {
            let time = start.addingTimeInterval(offset)
            recorder.record([state("000002", at: time)], at: time)
        }
        #expect(recorder.frames.count == 3)
        #expect(recorder.span == start.addingTimeInterval(20)...start.addingTimeInterval(60))
        let between = recorder.aircraft(at: start.addingTimeInterval(30))
        #expect(between.map(\.id.value) == ["000002"] && between[0].coordinate.longitude > 0)
        recorder.record([], at: start.addingTimeInterval(500))
        #expect(recorder.frames.count == 1)
    }

    @Test func replayShowsTheRecordingAndDropsTheSelection() {
        let model = LiveMapModel(provider: MockProvider(count: 1), region: .world)
        let start = Date(timeIntervalSince1970: 1000)
        model.apply(.success(AircraftSnapshot(aircraft: [state("000001", at: start)], fetchedAt: start)))
        let later = start.addingTimeInterval(200)
        model.apply(.success(AircraftSnapshot(aircraft: [state("000002", at: later)], fetchedAt: later)))
        #expect(model.filtered.map(\.id.value) == ["000002"])
        model.selection = ICAO24("000002")
        model.startReplay()
        #expect(model.selection == nil && model.filtered.map(\.id.value) == ["000001"])
        model.replayTime = nil
        #expect(model.filtered.map(\.id.value) == ["000002"])
    }
}

@MainActor
struct WatchByTailTests {
    @Test func findsByTailNumberAndAnnouncesEmergenciesOnce() async throws {
        let model = LiveMapModel(provider: MockProvider(count: 20), region: .world, directory: MockRouteDirectory())
        #expect(try await model.watchable(registration: "n100pp")?.registration == "N100PP")
        #expect(try await model.watchable(registration: "N000XX") == nil)
        #expect(try await model.watchable(registration: " ") == nil)
        let found = try await model.worldwideEmergencies()
        model.focus(on: found[0])
        #expect(model.newEmergencies().count == 1)
        #expect(model.newEmergencies().isEmpty)
    }
}

@MainActor
struct RouteSearchModelTests {
    @Test func looksUpOnlyUpToTheLimit() async throws {
        let model = LiveMapModel(provider: MockProvider(count: 60), region: .world, directory: MockRouteDirectory())
        let search = try #require(RouteSearch("ANC-SEA"))
        let results = try await model.flights(on: search)
        #expect(!results.found.isEmpty && results.found.count <= RouteSearch.lookupLimit)
        let other = try await model.flights(on: try #require(RouteSearch("SEA-ANC")))
        #expect(other.found.isEmpty)
    }
}

@Suite struct AirlineBadgeTests {
    @Test func theAirlineIsTheLettersBeforeTheNumber() {
        #expect(AirlineBadge.code(from: "ASA65") == "ASA")
        #expect(AirlineBadge.code(from: " dal1234 ") == "DAL")
        #expect(AirlineBadge.code(from: "N124PP") == nil)
        #expect(AirlineBadge.code(from: "ASAB") == nil)
        #expect(AirlineBadge.code(from: nil) == nil)
    }
}
