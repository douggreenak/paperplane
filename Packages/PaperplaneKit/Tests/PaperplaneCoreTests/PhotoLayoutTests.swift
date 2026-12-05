import Foundation
import Testing

@testable import PaperplaneCore

struct AircraftPhotoTests {
    private let json = #"""
        {"query":{"pages":[
        {"title":"File:Other plane.jpg","index":2,"imageinfo":[{"thumburl":"https://example.org/b.jpg",
        "descriptionurl":"https://example.org/b","extmetadata":{"LicenseShortName":{"value":"CC BY 2.0"},
        "Categories":{"value":"N619ASX|Airports"}}}]},
        {"title":"File:Alaska N619AS.jpg","index":3,"imageinfo":[{"thumburl":"https://example.org/c.jpg",
        "descriptionurl":"https://example.org/c","extmetadata":{"Artist":{"value":"<a href=\"x\">Ann &amp; Bo</a>"},
        "LicenseShortName":{"value":"CC BY-SA 4.0"},"Version":{"value":2}}}]},
        {"title":"File:In category.jpg","index":1,"imageinfo":[{"thumburl":"https://example.org/a.jpg",
        "descriptionurl":"https://example.org/a","extmetadata":{"LicenseShortName":{"value":"Public domain"},
        "Categories":{"value":"2018 at Juneau|N619AS (aircraft)"}}}]},
        {"title":"File:N619AS unlicensed.jpg","index":0,"imageinfo":[{"thumburl":"https://example.org/d.jpg",
        "descriptionurl":"https://example.org/d","extmetadata":{}}]}]}}
        """#

    @Test func keepsLicensedPhotosThatNameTheAircraftInSearchOrder() throws {
        let photos = try CommonsPhotos.decode(Data(json.utf8), registration: "N619AS")
        #expect(photos.map(\.page.lastPathComponent) == ["a", "c"])
        #expect(photos[0].credit == "Unknown author · Public domain")
        #expect(photos[1].credit == "Ann & Bo · CC BY-SA 4.0")
    }

    @Test func noMatchesIsEmpty() throws {
        #expect(try CommonsPhotos.decode(Data(#"{"batchcomplete":true}"#.utf8), registration: "N1").isEmpty)
    }
}

struct AirportLayoutTests {
    private let json = #"""
        {"elements":[
        {"type":"node","id":1,"lat":61.1,"lon":-150.0,"tags":{"aeroway":"gate","ref":"C10"}},
        {"type":"node","id":2,"lat":61.1,"lon":-150.1,"tags":{"aeroway":"gate","ref":"C2"}},
        {"type":"node","id":3,"lat":61.1,"lon":-150.2,"tags":{"aeroway":"gate","ref":"C2"}},
        {"type":"node","id":4,"lat":61.1,"lon":-150.2,"tags":{"aeroway":"gate"}},
        {"type":"way","id":5,"tags":{"aeroway":"terminal","name":"North"},
        "geometry":[{"lat":1,"lon":1},{"lat":2,"lon":1},{"lat":2,"lon":2},{"lat":1,"lon":1}]},
        {"type":"relation","id":6,"tags":{"aeroway":"terminal"},"members":[
        {"role":"outer","geometry":[{"lat":1,"lon":1},{"lat":2,"lon":1},{"lat":2,"lon":2}]},
        {"role":"outer","geometry":[{"lat":1,"lon":1},{"lat":2,"lon":2}]},
        {"role":"inner","geometry":[{"lat":1,"lon":1},{"lat":2,"lon":1},{"lat":2,"lon":2}]}]}]}
        """#

    @Test func joinsOutlinePiecesIntoClosedRings() throws {
        func point(_ latitude: Double, _ longitude: Double) -> Coordinate {
            Coordinate(latitude: latitude, longitude: longitude)
        }
        let a = point(0, 0), b = point(1, 0), c = point(1, 1), d = point(0, 1)
        // The second piece runs backwards, and the last one leads nowhere.
        let rings = OSMAirportLayout.joined([[a, b], [c, b], [c, d, a], [point(5, 5), point(6, 6)]])
        #expect(rings == [[a, b, c, d, a]])
        let layout = try OSMAirportLayout.decode(Data(json.utf8))
        #expect(layout.terminals.last?.outline.count == 4)
    }

    @Test func savedLayoutsRoundTrip() throws {
        let cache = LayoutCache(directory: .temporaryDirectory.appending(path: "layouts-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: cache.directory) }
        let place = Coordinate(latitude: 61.1743, longitude: -149.9962)
        #expect(cache.load(place) == nil)
        let layout = try OSMAirportLayout.decode(Data(json.utf8))
        cache.save(layout, for: place)
        let saved = try #require(cache.load(place))
        #expect(saved.layout == layout)
        #expect(saved.age < 60)
    }

    @Test func readsGatesAndTerminals() throws {
        let layout = try OSMAirportLayout.decode(Data(json.utf8))
        #expect(layout.gates.map(\.name) == ["C2", "C10"])
        #expect(layout.terminals.map(\.name) == ["North", nil])
        #expect(layout.gate(named: "c-02")?.name == "C2")
        #expect(layout.gate(named: "c 10")?.name == "C10")
        #expect(layout.gate(named: "C1") == nil)
        #expect(layout.gate(named: "") == nil)
    }
}
