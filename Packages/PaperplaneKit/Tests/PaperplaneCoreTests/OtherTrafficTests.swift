import Foundation
import Testing

@testable import PaperplaneCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

@Test func gliderBeaconsAreRead() throws {
    let line =
        "FLRDDE626>OGFLR,qAS,EGHL:/074548h5111.32N/00102.04W'086/007/A=000607 !W80! id06DDE626 -019fpm +0.0rot"
    let contact = try #require(OGNBeacon.parse(line[...], at: now))
    #expect(contact.id == "ogn-DDE626")
    #expect(contact.name == "Glider")
    #expect(abs(contact.coordinate.latitude - (51 + 11.328 / 60)) < 1e-9)
    #expect(abs(contact.coordinate.longitude + (1 + 2.040 / 60)) < 1e-9)
    #expect(contact.course == 86)
    #expect(abs((contact.altitude ?? 0) - 607 * UnitConversion.metersPerFoot) < 0.001)
}

@Test func beaconsThatMustNotBeShownAreDropped() {
    func parse(_ id: String, tocall: String = "OGFLR") -> OtherContact? {
        let line = "FLRDDE626>\(tocall),qAS,EGHL:/074548h3345.36S/01826.24E'086/007/A=000607 id\(id)DDE626"
        return OGNBeacon.parse(line[...], at: now)
    }
    #expect(parse("06")?.coordinate.latitude ?? 0 < 0)
    // Stealth, no tracking, a fixed obstacle, and a repeated ADS-B position.
    #expect(parse("86") == nil)
    #expect(parse("46") == nil)
    #expect(parse("3E") == nil)
    #expect(parse("06", tocall: "OGADSB") == nil)
    // Server comments and ground station reports.
    #expect(OGNBeacon.parse("# aprsc 3.0.2", at: now) == nil)
    #expect(OGNBeacon.parse("EGHL>OGNSDR,TCPIP*:/074548h5111.32NI00102.04W&/A=000607", at: now) == nil)
}

@Test func shipPositionsAreReadAndUnknownValuesDropped() throws {
    let data = Data(
        """
        {"features":[{"mmsi":230094210,"geometry":{"type":"Point","coordinates":[25.1,60.2]},
        "properties":{"sog":102.3,"cog":360,"timestampExternal":1796446620490}}]}
        """.utf8)
    let ship = try #require(try ShipData.decode(data).first)
    #expect(ship.coordinate == Coordinate(latitude: 60.2, longitude: 25.1))
    #expect(ship.speed == nil)
    #expect(ship.course == nil)
    #expect(BoundingBox(south: 59, west: 22, north: 61, east: 26).hasShipCoverage)
    #expect(!BoundingBox(south: 59, west: -154, north: 63, east: -146).hasShipCoverage)
}

@Test func spaceStationPositionFollowsItsOrbit() throws {
    let data = Data(
        """
        [{"OBJECT_NAME":"ISS (ZARYA)","NORAD_CAT_ID":25544,"EPOCH":"2026-12-04T13:17:03.930144",
        "MEAN_MOTION":15.49715844,"MEAN_MOTION_DOT":7.806e-5,"ECCENTRICITY":0.00073586,"INCLINATION":51.6304,
        "RA_OF_ASC_NODE":176.9557,"ARG_OF_PERICENTER":94.4444,"MEAN_ANOMALY":265.7385},
        {"OBJECT_NAME":"POISK","NORAD_CAT_ID":36086,"EPOCH":"2026-12-04T13:17:03.930144",
        "MEAN_MOTION":15.49715844,"ECCENTRICITY":0.00073586,"INCLINATION":51.6304,
        "RA_OF_ASC_NODE":176.9557,"ARG_OF_PERICENTER":94.4444,"MEAN_ANOMALY":265.7385}]
        """.utf8)
    let orbits = try Orbit.decode(data)
    #expect(orbits.map(\.NORAD_CAT_ID) == [25544])
    let station = try #require(orbits.first)
    let epoch = try #require(station.epoch)
    for minutes in stride(from: 0.0, through: 180, by: 7) {
        let place = try #require(station.position(at: epoch.addingTimeInterval(minutes * 60)))
        #expect(abs(place.coordinate.latitude) <= 52)
        #expect((400_000...450_000).contains(place.altitude))
    }
    // wheretheiss.at, which uses the full model, put the station here at that moment.
    let checked = try #require(station.position(at: Date(timeIntervalSince1970: 1796446724)))
    let reference = Coordinate(latitude: 37.5614, longitude: 62.2782)
    #expect(checked.coordinate.distance(to: reference) < 40_000)
    let speed = try #require(station.contact(at: epoch)?.speed)
    // Ground speed of a low orbit, a bit under 8 km/s.
    #expect((6500...7800).contains(speed))
    #expect(station.position(at: epoch.addingTimeInterval(30 * 86400)) == nil)
}
