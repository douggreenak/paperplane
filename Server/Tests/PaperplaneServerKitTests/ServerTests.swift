import Foundation
import Hummingbird
import HummingbirdTesting
import PaperplaneCore
import Testing

@testable import PaperplaneServerKit

let airports = AirportDatabase.bundled
/// A fixed instant, so that nothing depends on the day the tests run.
let departure = Date(timeIntervalSince1970: 1_800_000_000)

func sample(number: String = "AS65", from: String = "ANC", to: String = "SEA", leaves: Date = departure) -> Flight {
    Flight(
        number: number, callsign: "ASA65",
        origin: FlightEndpoint(airport: airports.airport(code: from)!, times: FlightTimes(scheduled: leaves)),
        destination: FlightEndpoint(
            airport: airports.airport(code: to)!,
            times: FlightTimes(scheduled: leaves.addingTimeInterval(3 * 3600))))
}

func aircraft(
    at place: Coordinate, altitude: Double?, onGround: Bool, time: Date, speed: Double = 220
) -> AircraftState {
    AircraftState(
        aircraft: Aircraft(icao24: ICAO24("abc123")!), callsign: "ASA65", coordinate: place, altitude: altitude,
        groundSpeed: speed, track: 140, verticalRate: 0, onGround: onGround, squawk: nil, originCountry: nil,
        positionTime: time, source: .mock)
}

func scratch() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "paperplane-\(UUID().uuidString)")
}

@Suite struct DiffTests {
    @Test func departureThenLandingAreEachToldOnce() {
        let flight = sample()
        var watch = Watch(observation: FlightObservation(flightID: flight.id))
        let origin = flight.origin.airport.coordinate
        let destination = flight.destination.airport.coordinate
        func look(_ state: AircraftState?, _ time: Date) -> (events: [ServerEvent], departureDelay: TimeInterval?) {
            FlightDiff.observe(&watch, flight: flight, state: state, airports: airports, now: time)
        }
        #expect(
            look(aircraft(at: origin, altitude: 40, onGround: true, time: departure, speed: 0), departure).events
                .isEmpty)
        let up = departure.addingTimeInterval(45 * 60)
        let airborne = aircraft(at: origin.moved(by: 15_000, bearing: 140), altitude: 1500, onGround: false, time: up)
        let first = look(airborne, up)
        #expect(first.events.map(\.kind) == [.departed])
        // Half an hour past schedule once taxiing is allowed for.
        #expect(first.departureDelay == TimeInterval(30 * 60))
        #expect(look(airborne, up.addingTimeInterval(60)).events.isEmpty)
        let down = up.addingTimeInterval(3 * 3600)
        let landed = look(aircraft(at: destination, altitude: 100, onGround: true, time: down, speed: 5), down)
        #expect(landed.events.map(\.kind) == [.landed])
        #expect(watch.observation.landed == down)
        #expect(!watch.observation.landingIsAssumed)
        #expect(look(airborne, down.addingTimeInterval(600)).events.isEmpty)
    }

    @Test func silenceLowBesideTheDestinationIsAnAssumedLanding() {
        let flight = sample()
        var watch = Watch(observation: FlightObservation(flightID: flight.id))
        let near = flight.destination.airport.coordinate.moved(by: 12_000, bearing: 330)
        let time = departure.addingTimeInterval(3 * 3600)
        _ = FlightDiff.observe(
            &watch, flight: flight, state: aircraft(at: near, altitude: 500, onGround: false, time: time),
            airports: airports, now: time)
        let soon = FlightDiff.observe(
            &watch, flight: flight, state: nil, airports: airports, now: time.addingTimeInterval(120))
        #expect(soon.events.isEmpty)
        let later = FlightDiff.observe(
            &watch, flight: flight, state: nil, airports: airports, now: time.addingTimeInterval(700))
        #expect(later.events.map(\.kind) == [.landed])
        #expect(watch.observation.landingIsAssumed)
        #expect(watch.observation.landed == time)
    }

    @Test func silenceInCruiseMeansNothing() {
        let flight = sample()
        var watch = Watch(observation: FlightObservation(flightID: flight.id))
        let middle = flight.origin.airport.coordinate.greatCircle(to: flight.destination.airport.coordinate)[32]
        _ = FlightDiff.observe(
            &watch, flight: flight, state: aircraft(at: middle, altitude: 11_000, onGround: false, time: departure),
            airports: airports, now: departure)
        let later = FlightDiff.observe(
            &watch, flight: flight, state: nil, airports: airports, now: departure.addingTimeInterval(3600))
        #expect(later.events.isEmpty)
        #expect(watch.observation.landed == nil)
        // Joining half way through says nothing about the take-off.
        #expect(watch.observation.departed == nil)
    }

    @Test func landingElsewhereIsADiversion() {
        let flight = sample()
        var watch = Watch(observation: FlightObservation(flightID: flight.id))
        let juneau = airports.airport(code: "JNU")!.coordinate
        _ = FlightDiff.observe(
            &watch, flight: flight,
            state: aircraft(at: juneau.moved(by: 20_000, bearing: 0), altitude: 900, onGround: false, time: departure),
            airports: airports, now: departure)
        let found = FlightDiff.observe(
            &watch, flight: flight,
            state: aircraft(at: juneau, altitude: 10, onGround: true, time: departure.addingTimeInterval(600)),
            airports: airports, now: departure.addingTimeInterval(600))
        #expect(found.events.map(\.kind) == [.diverted])
        #expect(found.events.first?.detail.contains("JNU") == true)
        #expect(watch.observation.divertedTo == juneau)
    }
}

@Suite struct PredictorTests {
    private let now = departure.addingTimeInterval(-2 * 3600)

    @Test func nothingKnownMeansNoDelayWithLowConfidence() throws {
        let found = try #require(DelayPredictor.predict(sample(), inputs: .init(), now: now))
        #expect(found.delay == 0)
        #expect(found.confidence == .low)
        #expect(found.reasons.isEmpty)
    }

    @Test func aLateIncomingAircraftDelaysTheDeparture() throws {
        let flight = sample()
        let seattle = airports.airport(code: "SEA")!
        var inputs = DelayPredictor.Inputs()
        inputs.inbound = .inbound(
            aircraft(at: seattle.coordinate, altitude: 5000, onGround: false, time: now), from: seattle,
            distance: 1_000_000, estimatedArrival: departure.addingTimeInterval(10 * 60))
        inputs.originWeather = .ifr
        let found = try #require(DelayPredictor.predict(flight, inputs: inputs, now: now))
        #expect(found.delay == TimeInterval(50 * 60))
        #expect(found.confidence == .medium)
        #expect(found.reasons.count == 2)
    }

    @Test func oldAndFarOffFlightsAreNotPredicted() {
        #expect(DelayPredictor.predict(sample(), inputs: .init(), now: departure.addingTimeInterval(60)) == nil)
        #expect(DelayPredictor.predict(sample(), inputs: .init(), now: departure.addingTimeInterval(-90_000)) == nil)
    }

    @Test func faaDurationsAreRead() {
        #expect(DelayPredictor.minutes("45 minutes") == 45)
        #expect(DelayPredictor.minutes("1 hour and 5 minutes") == 65)
        #expect(DelayPredictor.minutes("2 hours") == 120)
        #expect(DelayPredictor.minutes("Increasing") == nil)
    }
}

@Suite struct StoreTests {
    @Test func twoDevicesEndUpWithTheSameFlights() async throws {
        let store = try Store(directory: scratch())
        var phone = SyncState()
        var mac = SyncState()
        var onPhone: [UUID: SyncFlight] = [:]
        var onMac: [UUID: SyncFlight] = [:]
        func sync(_ state: inout SyncState, _ flights: inout [UUID: SyncFlight]) async throws {
            let sent = flights
            let response = try await store.sync(state.request(for: sent))
            for (id, value) in state.apply(response, sent: sent, current: flights) { flights[id] = value }
        }
        let flight = sample()
        onPhone[flight.id] = SyncFlight(flight: flight, notes: "window", tripName: "Home")
        try await sync(&phone, &onPhone)
        try await sync(&mac, &onMac)
        #expect(onMac == onPhone)

        onMac[flight.id]?.notes = "aisle"
        try await sync(&mac, &onMac)
        try await sync(&phone, &onPhone)
        #expect(onPhone[flight.id]?.notes == "aisle")

        onPhone[flight.id] = nil
        try await sync(&phone, &onPhone)
        // The other device edited before hearing of the deletion, which still wins.
        onMac[flight.id]?.notes = "middle"
        try await sync(&mac, &onMac)
        #expect(onMac.isEmpty)
        #expect(await store.liveFlights().isEmpty)
        // Nothing left to say.
        #expect(phone.request(for: onPhone).changes.isEmpty)
        #expect(mac.request(for: onMac).changes.isEmpty)
    }

    @Test func aDeviceThatHasNotSeenACopyCannotOverwriteIt() async throws {
        let store = try Store(directory: scratch())
        let flight = sample()
        var first = SyncState()
        _ = try await store.sync(first.request(for: [flight.id: SyncFlight(flight: flight, notes: "kept")]))
        let response = try await store.sync(
            SyncRequest(
                since: 0, serverID: nil,
                changes: [SyncChange(id: flight.id, base: nil, value: SyncFlight(flight: flight, notes: "other"))]))
        #expect(response.records.map { $0.value?.notes } == ["kept"])
    }

    @Test func stateSurvivesRestartAndDamageIsNotOverwritten() async throws {
        let folder = scratch()
        let flight = sample()
        let first = try Store(directory: folder)
        _ = try await first.sync(SyncState().request(for: [flight.id: SyncFlight(flight: flight)]))
        let id = await first.serverID()
        let second = try Store(directory: folder)
        #expect(await second.flight(flight.id)?.flight.number == "AS65")
        #expect(await second.serverID() == id)

        try await second.backUp(now: departure)
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "backups").path)
        #expect(backups.count == 1)
        try Data("{".utf8).write(to: folder.appending(path: "state.json"))
        #expect(throws: Store.Unreadable.self) { try Store(directory: folder) }
        try Store.restore(from: folder.appending(path: "backups/\(backups[0])"), to: folder)
        let restored = try Store(directory: folder)
        #expect(await restored.flight(flight.id) != nil)
        #expect(await restored.serverID() != id)
    }

    @Test func historyIsFilteredByTimeAndPlaceAndPruned() async throws {
        let history = try History(directory: scratch(), days: 1, limit: 1_000_000)
        let anchorage = airports.airport(code: "ANC")!.coordinate
        let seattle = airports.airport(code: "SEA")!.coordinate
        for minute in 0..<300 {
            let time = departure.addingTimeInterval(Double(minute) * 60)
            let states = [anchorage, seattle].map { aircraft(at: $0, altitude: 100, onGround: false, time: time) }
            try await history.record(HistoryFrame(time: time, aircraft: states.map(HistoryAircraft.init)))
        }
        let alaska = BoundingBox(south: 55, west: -170, north: 72, east: -130)
        let page = await history.frames(from: departure, to: departure.addingTimeInterval(86_400), in: alaska)
        #expect(page.isSampled)
        #expect(page.frames.count == 120)
        #expect(page.frames.first?.time == departure)
        #expect(page.frames.allSatisfy { $0.aircraft.count == 1 })
        await history.prune(now: departure.addingTimeInterval(3 * 86_400))
        #expect(await history.size() == 0)
    }

    @Test func oldTrafficIsThinnedToAFrameEachQuarterHour() async throws {
        let history = try History(directory: scratch(), days: 7, limit: 1_000_000)
        for minute in 0..<60 {
            try await history.record(
                HistoryFrame(time: departure.addingTimeInterval(Double(minute) * 60), aircraft: []))
        }
        let end = departure.addingTimeInterval(3600)
        await history.prune(now: end)
        #expect(await history.frames(from: departure, to: end, in: .world).frames.count == 60)
        await history.prune(now: end.addingTimeInterval(2 * 86_400))
        let thinned = await history.frames(from: departure, to: end, in: .world).frames
        #expect((4...6).contains(thinned.count))
        #expect(thinned.first?.time == departure)
    }

    @Test func lastingTroubleIsReportedOnceAndThenItsEnd() {
        var health = Health()
        func after(_ minutes: Double, _ problem: String?) -> String? {
            health.note(problem: problem, now: departure.addingTimeInterval(minutes * 60))
        }
        #expect(after(0, "down") == nil)
        #expect(after(5, "down") == nil)
        #expect(after(16, "down")?.contains("16 minutes") == true)
        #expect(after(30, "down") == nil)
        #expect(after(31, nil) == "Paperplane server is working again.")
        // Trouble that passes quickly is never mentioned.
        #expect(after(40, "down") == nil)
        #expect(after(41, nil) == nil)
    }

    @Test func settingsAreChecked() throws {
        let good = try Configuration(environment: ["PAPERPLANE_RECORD": "58,-155,64,-145", "PAPERPLANE_PORT": "9000"])
        #expect(good.port == 9000)
        #expect(good.recordRegion?.north == 64)
        #expect(good.host == "127.0.0.1")
        for bad in [
            ["PAPERPLANE_TOKEN": "short"], ["PAPERPLANE_RECORD": "1,2,3"], ["PAPERPLANE_RECORD_SECONDS": "5"],
            ["PAPERPLANE_ALERT_URL": "mailto:someone"],
            ["PAPERPLANE_RECEIVER": "not an address"],
        ] {
            #expect(throws: Configuration.Invalid.self) { try Configuration(environment: bad) }
        }
    }
}

/// A feed that shows whatever the test last put there.
actor Stage: FlightDataProvider {
    let id = ProviderID.mock
    var showing: [AircraftState] = []

    func show(_ states: [AircraftState]) { showing = states }
    func snapshot(in region: BoundingBox) -> AircraftSnapshot {
        AircraftSnapshot(aircraft: showing, fetchedAt: departure)
    }
    func state(of icao24: ICAO24) -> AircraftState? { showing.first }
    func search(_ query: AircraftQuery) -> [AircraftState] {
        if case .callsign(let value) = query { return showing.filter { $0.callsign == value } }
        return []
    }
}

struct Quiet: AirportInfoSource {
    func metar(icao: String) async throws -> Metar? { nil }
    func taf(icao: String) async throws -> Taf? { nil }
    func notices(iata: String) async throws -> [AirportNotice] { [] }
}

@Suite struct EndToEndTests {
    private let token = "0123456789abcdef0123"

    private func make(_ stage: Stage) throws -> (Server, Poller) {
        let folder = scratch()
        let store = try Store(directory: folder)
        let history = try History(directory: folder, days: 7, limit: 1_000_000)
        let poller = Poller(
            store: store, history: history, provider: stage, directory: MockRouteDirectory(), info: Quiet(),
            recordRegion: .world)
        return (Server(store: store, history: history, poller: poller, token: token, recordsTraffic: true), poller)
    }

    @Test func theAppsClientCanDoEverything() async throws {
        let stage = Stage()
        let (server, poller) = try make(stage)
        let leaves = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 - 600).rounded())
        var booked = sample(leaves: leaves)
        booked.booking = Booking(seat: "12A", confirmationCode: "SECRET1")
        let flight = booked
        try await server.application(host: "127.0.0.1", port: 0).test(.live) { running in
            let port = try #require(running.port)
            let base = URL(string: "http://localhost:\(port)")!
            let client = ServerClient(baseURL: base, token: token)

            let stranger = ServerClient(baseURL: base, token: "wrong-token-wrong-token")
            await #expect(throws: ServerError.unauthorized) { try await stranger.status() }

            var state = SyncState()
            let mine = [flight.id: SyncFlight(flight: flight, notes: "private note")]
            _ = state.apply(try await client.sync(state.request(for: mine)), sent: mine, current: mine)
            #expect(try await client.status().flights == 1)

            let origin = flight.origin.airport.coordinate
            await stage.show([
                aircraft(at: origin.moved(by: 20_000, bearing: 140), altitude: 2000, onGround: false, time: .now)
            ])
            await poller.tick(now: .now)

            let observations = try await client.observations()
            #expect(observations.first?.departed != nil)
            let events = try await client.events(after: 0)
            #expect(events.events.map(\.kind) == [.departed])
            #expect(try await client.events(after: events.latest).events.isEmpty)
            #expect(try await client.track(flight: flight.id).points.count == 1)
            let past = try await client.traffic(
                from: .now.addingTimeInterval(-3600), to: .now.addingTimeInterval(60), in: .world)
            #expect(past.frames.first?.aircraft.count == 1)

            let link = try await client.share(flight: flight.id)
            let (data, _) = try await URLSession.shared.data(from: link)
            let page = String(decoding: data, as: UTF8.self)
            #expect(page.contains("AS65"))
            #expect(page.contains("In the air"))
            #expect(!page.contains("SECRET1") && !page.contains("12A") && !page.contains("private note"))
            try await client.stopSharing(flight: flight.id)
            let (_, gone) = try await URLSession.shared.data(from: link)
            #expect((gone as? HTTPURLResponse)?.statusCode == 404)

            // Deleting it takes everything about it away.
            _ = state.apply(try await client.sync(state.request(for: [:])), sent: [:], current: [:])
            await #expect(throws: ServerError.notFound) { try await client.track(flight: flight.id) }
            #expect(try await client.events(after: 0).events.isEmpty)
        }
    }

    @Test func badRequestsAreRefused() async throws {
        let (server, _) = try make(Stage())
        try await server.application(host: "127.0.0.1", port: 0).test(.router) { client in
            let headers: HTTPFields = [.authorization: "Bearer \(token)"]
            try await client.execute(uri: "/health", method: .get) { #expect($0.status == .ok) }
            try await client.execute(uri: "/v1/status", method: .get) { #expect($0.status == .unauthorized) }
            try await client.execute(uri: "/v1/sync", method: .post, headers: headers, body: .init(string: "no")) {
                #expect($0.status == .badRequest)
            }
            try await client.execute(uri: "/v1/flights/nope/track", method: .get, headers: headers) {
                #expect($0.status == .badRequest)
            }
            try await client.execute(
                uri: "/v1/history?from=2026-01-01T00:00:00Z&to=2026-02-01T00:00:00Z", method: .get, headers: headers
            ) {
                #expect($0.status == .badRequest)
            }
            try await client.execute(uri: "/s/unknown", method: .get) { #expect($0.status == .notFound) }
        }
    }
}
