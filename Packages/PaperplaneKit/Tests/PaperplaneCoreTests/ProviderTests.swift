import Foundation
import Testing

@testable import PaperplaneCore

struct ProviderTests {
    let london = BoundingBox(south: 51, west: -1, north: 52, east: 0)

    @Test func decodesRecordedOpenSkyResponse() async throws {
        let transport = StubTransport([HTTPResponse(status: 200, body: try fixture("opensky"))])
        let snapshot = try await OpenSkyProvider(client: client(transport)).snapshot(in: london)
        #expect(snapshot.aircraft.count == 5)
        let first = try #require(snapshot.aircraft.first)
        #expect(first.callsign == "BCS2696")
        #expect(first.altitude == 1645.92)
        #expect(first.originCountry == "Austria")
        #expect(snapshot.aircraft[1].onGround)
        #expect(snapshot.aircraft[1].callsign == nil)
        #expect(transport.urls[0].query()?.contains("lamin=51.0000") == true)
    }

    @Test func openSkyHandlesEmptySky() throws {
        #expect(try OpenSkyProvider.decode(Data(#"{"time":1,"states":null}"#.utf8)).states.isEmpty)
    }

    @Test func openSkyCreditCosts() {
        #expect(OpenSkyProvider.creditCost(of: london) == 1)
        #expect(OpenSkyProvider.creditCost(of: .world) == 4)
    }

    @Test func decodesRecordedReadsbResponse() throws {
        let decoded = try ReadsbProvider.decode(try fixture("adsblol"), source: .adsbLol)
        #expect(!decoded.states.isEmpty)
        let cargo = try #require(decoded.states.first { $0.callsign == "BCS2696" })
        #expect(cargo.aircraft.registration == "OE-LNZ")
        #expect(cargo.aircraft.typeCode == "B752")
        #expect(cargo.aircraft.category == .large)
        #expect(abs(try #require(cargo.altitude) - 4975 * 0.3048) < 0.01)
        #expect(decoded.states.contains { $0.onGround && $0.altitude == nil })
    }

    @Test func readsbClampsRadiusAndReportsPartialCoverage() async throws {
        let transport = StubTransport([HTTPResponse(status: 200, body: Data(#"{"now":1000,"ac":[]}"#.utf8))])
        let snapshot = try await ReadsbProvider.adsbLol(client: client(transport)).snapshot(in: .world)
        #expect(!snapshot.isComplete)
        #expect(transport.urls[0].path().hasSuffix("/dist/250"))
    }

    @Test func mergedProviderSurvivesOneFailure() async throws {
        let good = StubTransport([HTTPResponse(status: 200, body: try fixture("opensky"))])
        let bad = StubTransport([HTTPResponse(status: 403)])
        let merged = MergedProvider([
            ReadsbProvider.airplanesLive(client: client(bad)),
            OpenSkyProvider(client: client(good)),
        ])
        let snapshot = try await merged.snapshot(in: london)
        #expect(snapshot.aircraft.count == 5)
        #expect(snapshot.failures.keys.contains(.airplanesLive))
    }

    @Test func mergedProviderThrowsWhenAllFail() async {
        let bad = StubTransport([HTTPResponse(status: 403)])
        let merged = MergedProvider([OpenSkyProvider(client: client(bad))])
        await #expect(throws: HTTPError.status(403)) { try await merged.snapshot(in: london) }
    }

    @Test func mockTrafficMoves() async throws {
        let clock = FakeClock()
        let mock = MockProvider(count: 3, clock: clock)
        let before = try await mock.snapshot(in: .world).aircraft
        clock.advance(30)
        let after = try await mock.snapshot(in: .world).aircraft
        #expect(before.count == 3)
        #expect(before[0].coordinate != after[0].coordinate)
    }

    @Test func updatesStreamKeepsPolling() async {
        var count = 0
        for await result in MockProvider(count: 1).updates(in: .world, every: 1, clock: FakeClock()) {
            if case .success = result { count += 1 }
            if count == 3 { break }
        }
        #expect(count == 3)
    }
}
