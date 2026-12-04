import Foundation
import Testing

@testable import PaperplaneCore

struct LayerTests {
    @Test func decodesStationsAndSkipsBadOnes() throws {
        let json =
            #"[{"icaoId":"PATK","lat":62.3,"lon":-150.1,"fltCat":"IFR","rawOb":"X","name":"Talkeetna"},{"icaoId":"NOPOS","rawOb":"Y"}]"#
        let stations = try PublicMapLayers.decodeStations(Data(json.utf8))
        #expect(stations.map(\.id) == ["PATK"])
        #expect(stations[0].category == .ifr)
        #expect(try PublicMapLayers.decodeStations(Data()).isEmpty)
    }

    @Test func decodesBothSigmetShapes() throws {
        let ring = #"[{"lat":1,"lon":1},{"lat":2,"lon":1},{"lat":2,"lon":2}]"#
        let json = """
            [{"hazard":"CONVECTIVE","validTimeTo":2000,"altitudeHi2":45000,"altitudeLow1":null,"rawAirSigmet":"US","coords":\(ring)},
             {"hazard":"TURB","validTimeTo":2000,"base":10000,"top":20000,"rawSigmet":"INTL","coords":[\(ring),\(ring)]},
             {"hazard":"VA","validTimeTo":2000,"coords":[{"lat":1,"lon":1}]},
             {"hazard":"TS","validTimeTo":2000,"coords":null}]
            """
        let hazards = try PublicMapLayers.decodeHazards(Data(json.utf8))
        #expect(hazards.map(\.title) == ["Thunderstorms", "Turbulence", "Turbulence"])
        #expect(Set(hazards.map(\.id)).count == 3)
        #expect(hazards[0].floor == nil)
        #expect(abs(hazards[1].ceiling! - 6096) < 0.01)
    }

    @Test func decodesAirspace() throws {
        let json = """
            {"type":"FeatureCollection","features":[
             {"geometry":{"type":"Polygon","coordinates":[[[-150,61],[-149,61],[-149,62],[-150,61]]]},
              "properties":{"OBJECTID":1,"NAME":"C","CLASS":"C","LOWER_VAL":0,"LOWER_CODE":"SFC","UPPER_VAL":4100,"UPPER_CODE":"MSL"}},
             {"geometry":{"type":"MultiPolygon","coordinates":[[[[-150,61],[-149,61],[-149,62]]],[[[-140,61],[-139,61],[-139,62]]]]},
              "properties":{"OBJECTID":2,"NAME":"R-2203A","TYPE_CODE":"R","CLASS":null,"LOWER_VAL":"0","LOWER_CODE":"SFC","UPPER_VAL":"180","UPPER_UOM":"FL"}},
             {"geometry":null,"properties":{}}]}
            """
        let areas = try PublicMapLayers.decodeAirspace(Data(json.utf8), prefix: "t")
        #expect(areas.map(\.kind) == [.classC, .restricted, .restricted])
        #expect(areas[0].floor == "Surface" && areas[0].ceiling.hasSuffix("ft MSL"))
        #expect(areas[1].ceiling == "FL180")
        #expect(areas[0].polygon[0] == Coordinate(latitude: 61, longitude: -150))
        #expect(Set(areas.map(\.id)).count == 3)
    }

    @Test func boxesIntersectAcrossTheAntimeridian() {
        let pacific = BoundingBox(south: 0, west: 170, north: 10, east: -170)
        #expect(pacific.intersects(BoundingBox(south: 5, west: -175, north: 6, east: -174)))
        #expect(!pacific.intersects(BoundingBox(south: 5, west: 0, north: 6, east: 1)))
        #expect(BoundingBox(enclosing: []) == nil)
    }

    @Test func skyPosition() throws {
        let observer = Coordinate(latitude: 0, longitude: 0)
        func state(_ metersEast: Double, altitude: Double?) -> AircraftState {
            AircraftState(
                aircraft: Aircraft(icao24: ICAO24("abc123")!),
                coordinate: observer.moved(by: metersEast, bearing: 90), altitude: altitude, positionTime: .now,
                source: .mock)
        }
        let near = try #require(SkyPosition(of: state(10_000, altitude: 10_000), from: observer))
        #expect(abs(near.elevation - 45) < 0.1 && abs(near.azimuth - 90) < 0.1)
        let far = try #require(SkyPosition(of: state(400_000, altitude: 5000), from: observer))
        #expect(far.elevation < 0)
        #expect(SkyPosition(of: state(1, altitude: nil), from: observer) == nil)
        #expect([0, 44, 90, 350, -45].map { SkyPosition.compass($0) } == ["N", "NE", "E", "N", "NW"])
    }

    @Test func readsReceiverAddresses() {
        func address(_ text: String) -> String? { LocalReceiverProvider.url(from: text)?.absoluteString }
        #expect(address("192.168.1.5") == "http://192.168.1.5/data/aircraft.json")
        #expect(address(" pi.local:8080/ ") == "http://pi.local:8080/data/aircraft.json")
        #expect(address("http://pi/tar1090") == "http://pi/tar1090/data/aircraft.json")
        #expect(address("https://host/x/aircraft.json") == "https://host/x/aircraft.json")
        #expect(address("") == nil && address("ftp://host") == nil && address("two words") == nil)
        #expect(address("http://user:pw@host") == nil)
    }

    @Test func decodesAReceiverFile() throws {
        let json =
            #"{"now":1700000000.5,"messages":1,"aircraft":[{"hex":"abc123","flight":"ASA65 ","alt_baro":1000,"lat":61.0,"lon":-150.0,"seen_pos":2},{"hex":"ffffff"}]}"#
        let decoded = try ReadsbProvider.decode(Data(json.utf8), source: .receiver)
        #expect(decoded.states.map(\.callsign) == ["ASA65"])
        #expect(decoded.time.timeIntervalSince1970 == 1_700_000_000.5)
    }
}
