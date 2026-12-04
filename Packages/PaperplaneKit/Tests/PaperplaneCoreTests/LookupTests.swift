import Foundation
import Testing

@testable import PaperplaneCore

struct LookupTests {
    @Test func decodesRecordedRoute() async throws {
        let transport = StubTransport([HTTPResponse(status: 200, body: try fixture("adsbdb-route"))])
        let directory = ADSBDBDirectory(client: client(transport))
        let route = try #require(try await directory.route(callsign: "EVA653"))
        #expect(route.origin.iata == "ORD")
        #expect(route.destination.icao == "RCTP")
        #expect(route.flightNumber == "BR653")
        _ = try await directory.route(callsign: "eva653 ")
        #expect(transport.urls.count == 1)
    }

    @Test func unknownRouteIsNilAndRemembered() async throws {
        let transport = StubTransport([HTTPResponse(status: 404)])
        let directory = ADSBDBDirectory(client: client(transport))
        #expect(try await directory.route(callsign: "ZZZ1") == nil)
        #expect(try await directory.route(callsign: "ZZZ1") == nil)
        #expect(transport.urls.count == 1)
    }

    @Test func decodesRecordedAirline() throws {
        #expect(try ADSBDBDirectory.decodeAirlines(try fixture("adsbdb-airline")).first?.icao == "ASA")
    }

    @Test func decodesRecordedRegistryEntry() async throws {
        let record = try ADSBDBDirectory.decodeRecord(try fixture("adsbdb-aircraft"))
        #expect(record.registration == "N322UP")
        #expect(record.manufacturer == "Boeing")
        #expect(record.owner == "United Parcel Service")
        let transport = StubTransport([HTTPResponse(status: 404)])
        let directory = ADSBDBDirectory(client: client(transport))
        #expect(try await directory.record(of: ICAO24("000000")!) == nil)
        #expect(try await directory.record(of: ICAO24("~29a1f0")!) == nil)
        #expect(transport.urls.count == 1)
    }

    @Test func airlineCodeFromCallsign() {
        #expect(SearchTerm.airlineDesignator(inCallsign: "ASA65") == "ASA")
        #expect(SearchTerm.airlineDesignator(inCallsign: "N322UP") == nil)
        #expect(SearchTerm.airlineDesignator(inCallsign: "ABC") == nil)
    }

    @Test func decodesRecordedTrack() throws {
        let track = try OpenSkyProvider.decodeTrack(try fixture("opensky-track"), icao24: ICAO24("440356")!)
        #expect(track.points.count == 12)
        #expect(track.points[0].coordinate.latitude == 49.0215)
        #expect(track.points[0].altitude == -304)
    }

    @Test func readsbSearchSanitizesPath() async throws {
        let transport = StubTransport([HTTPResponse(status: 200, body: Data(#"{"now":1,"ac":[]}"#.utf8))])
        let provider = ReadsbProvider.adsbLol(client: client(transport))
        _ = try await provider.search(.registration("b-16786/../x?"))
        #expect(transport.urls[0].absoluteString == "https://api.adsb.lol/v2/reg/B-16786X")
        #expect(try await provider.search(.callsign("//")).isEmpty)
        #expect(transport.urls.count == 1)
    }

    @Test func mergedTracksKeepOnePointPerInstant() {
        var a = Track(icao24: ICAO24("abc123")!)
        a.append(sample(at: 5))
        var b = Track(icao24: ICAO24("abc123")!)
        b.append(sample(at: 1))
        b.append(sample(at: 5))
        #expect(a.merged(with: b).points.map(\.time.timeIntervalSince1970) == [1, 5])
    }

    @Test func searchTermClassification() {
        #expect(SearchTerm("as 65").iataFlight?.airline == "AS")
        #expect(SearchTerm("B6123").iataFlight?.number == "123")
        #expect(SearchTerm("EVA653").iataFlight == nil)
        #expect(SearchTerm("EVA653").directQueries == [.callsign("EVA653")])
        #expect(SearchTerm("B-16786").directQueries == [.registration("B-16786")])
        #expect(SearchTerm("N322UP").directQueries.first == .registration("N322UP"))
        #expect(SearchTerm("b77l").directQueries.first == .type("B77L"))
        #expect(SearchTerm("Anchorage airport").directQueries.isEmpty)
    }

    @Test func filterCriteria() {
        var filter = AircraftFilter()
        let state = sample(callsign: "ASA65", altitude: 3000)
        #expect(!filter.isActive && filter.matches(state))
        filter.airline = "asa"
        filter.minimumAltitude = 2000
        filter.maximumSpeed = 150
        #expect(filter.matches(state))
        filter.minimumAltitude = 4000
        #expect(!filter.matches(state))
        filter = AircraftFilter()
        filter.militaryOnly = true
        #expect(!filter.matches(state))
        filter = AircraftFilter()
        filter.categories = [.rotorcraft]
        #expect(!filter.matches(state))
    }

    /// Reference values: solstices put the sun near ±23.44°, and at 12:00 UTC it is near the prime meridian.
    @Test func subsolarPoint() {
        let june = Solar.subsolarPoint(at: Date(timeIntervalSince1970: 1_782_043_200))  // 2026-06-21 12:00 UTC
        #expect(abs(june.latitude - 23.44) < 0.05)
        #expect(abs(june.longitude) < 1)
        let december = Solar.subsolarPoint(at: Date(timeIntervalSince1970: 1_797_854_400))  // 2026-12-21 12:00 UTC
        #expect(abs(december.latitude + 23.44) < 0.05)
    }

    @Test func nightFallsOppositeTheSun() {
        let date = Date(timeIntervalSince1970: 1_797_854_400)
        let polygons = Solar.nightPolygons(at: date)
        #expect(polygons.count == 4)
        // Northern winter: the dark pole is the north one.
        #expect(polygons.allSatisfy { $0.suffix(2).allSatisfy { $0.latitude == 85 } })
    }
}
