import Foundation
import Testing

@testable import PaperplaneCore

struct RouteSearchTests {
    @Test func readsRoutesAndIgnoresOtherText() {
        for text in ["ANC-SEA", "anc to sea", "ANC → SEA", "PANC/KSEA"] {
            #expect(RouteSearch(text)?.title == "ANC → SEA", "\(text)")
        }
        for text in ["N619AS", "AS65", "Anchorage", "ANC-ANC", "ANC-QQQQ", "C-GABC", "ANC SEA"] {
            #expect(RouteSearch(text) == nil, "\(text)")
        }
    }

    @Test func keepsAircraftThatCouldBeOnTheRoute() throws {
        let search = try #require(RouteSearch("ANC-SEA"))
        let path = search.origin.coordinate.greatCircle(to: search.destination.coordinate)
        let middle = path[path.count / 2]
        let onward = middle.bearing(to: search.destination.coordinate)
        func state(
            _ hex: String, _ coordinate: Coordinate, track: Double, onGround: Bool = false, callsign: String = "ASA1"
        ) -> AircraftState {
            AircraftState(
                aircraft: Aircraft(icao24: ICAO24(hex)!), callsign: callsign, coordinate: coordinate, track: track,
                onGround: onGround, positionTime: .now, source: .mock)
        }
        let found = search.candidates(in: [
            state("000005", search.origin.coordinate, track: onward),
            state("000006", middle, track: onward, callsign: "N100PP"),
            state("000001", middle, track: onward),
            state("000002", middle, track: onward + 180),
            state("000003", middle.moved(by: 900_000, bearing: onward + 90), track: onward),
            state("000004", middle, track: onward, onGround: true),
        ])
        #expect(found.map(\.id.value) == ["000001", "000005"])
    }
}
