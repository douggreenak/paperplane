import Foundation
import Testing

@testable import PaperplaneCore

struct AirportInfoTests {
    @Test func decodesRecordedMetar() throws {
        let metar = try #require(try PublicAirportInfo.decodeMetar(try fixture("metar")))
        #expect(metar.temperature == 2.2)
        #expect(metar.wind?.direction == 170)
        #expect(abs((metar.wind?.speed ?? 0) - 6 * 1852.0 / 3600) < 0.001)
        #expect(metar.visibility == "10+")
        #expect(metar.category == .mvfr)
        #expect(metar.clouds.count == 2)
    }

    @Test func variableWindAndNumericVisibility() throws {
        let body = #"[{"obsTime":1,"rawOb":"x","wdir":"VRB","wspd":3,"visib":1.5}]"#
        let metar = try #require(try PublicAirportInfo.decodeMetar(Data(body.utf8)))
        #expect(metar.wind != nil && metar.wind?.direction == nil)
        #expect(metar.visibility == "1.5")
    }

    @Test func decodesRecordedTaf() throws {
        let taf = try #require(try PublicAirportInfo.decodeTaf(try fixture("taf")))
        #expect(taf.periods.count == 2)
        #expect(taf.periods[1].change == "FM")
        #expect(taf.periods[0].weather == "-SHSN")
        #expect(taf.issued != nil)
    }

    @Test func silentStationIsNil() async throws {
        let transport = StubTransport([HTTPResponse(status: 204)])
        let info = PublicAirportInfo(weather: client(transport))
        #expect(try await info.metar(icao: "zzzz") == nil)
        #expect(try await info.metar(icao: "no") == nil)
        #expect(transport.urls.count == 1)
    }

    @Test func parsesRecordedFAAStatus() throws {
        let url = Bundle.module.url(forResource: "faa", withExtension: "xml", subdirectory: "Fixtures")!
        let notices = try FAAStatusParser.parse(try Data(contentsOf: url))
        let atlanta = notices.filter { $0.airport == "ATL" }
        #expect(atlanta.map(\.kind) == [.groundStop, .delay])
        #expect(atlanta[1].details.contains(.init(label: "Departure Min", value: "16 minutes")))
        #expect(notices.contains { $0.airport == "LAX" && $0.kind == .closure })
    }

    @Test func rejectsNonStatusDocuments() {
        #expect(throws: HTTPError.self) { try FAAStatusParser.parse(Data("<html></html>".utf8)) }
    }

    @Test func bundledRunways() throws {
        let anchorage = try #require(AirportDatabase.bundled.airport(code: "ANC"))
        let runways = RunwayDatabase.bundled.runways(at: anchorage)
        #expect(runways.count >= 3)
        #expect((runways.first?.length ?? 0) > 3000)
    }
}
