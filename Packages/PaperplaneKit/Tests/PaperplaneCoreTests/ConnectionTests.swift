import Foundation
import Testing

@testable import PaperplaneCore

struct ConnectionTests {
    private func airport(_ code: String, _ country: String) -> Airport {
        Airport(iata: code, name: code, coordinate: Coordinate(latitude: 0, longitude: 0), country: country)
    }

    private func flight(
        _ from: Airport, _ to: Airport, departs: Double, arrives: Double, terminals: (String?, String?) = (nil, nil)
    ) -> Flight {
        func time(_ minutes: Double) -> FlightTimes {
            FlightTimes(scheduled: Date(timeIntervalSince1970: minutes * 60))
        }
        return Flight(
            number: from.code + to.code,
            origin: FlightEndpoint(airport: from, times: time(departs), terminal: terminals.0),
            destination: FlightEndpoint(airport: to, times: time(arrives), terminal: terminals.1))
    }

    private var anc: Airport { airport("ANC", "US") }
    private var sea: Airport { airport("SEA", "US") }
    private var lhr: Airport { airport("LHR", "GB") }

    @Test func pairsEachArrivalWithTheNextDeparture() {
        let first = flight(anc, sea, departs: 0, arrives: 200)
        let next = flight(sea, anc, departs: 300, arrives: 500)
        let later = flight(sea, lhr, departs: 900, arrives: 1400)
        let found = Connection.find(in: [later, next, first])
        #expect(found.count == 1)
        #expect(found[0].outbound.id == next.id)
        #expect(found[0].layover == 6000)
        #expect(found[0].risk == .comfortable && !found[0].isInternational)
    }

    @Test func internationalAndTerminalChangesNeedLonger() {
        let first = flight(anc, sea, departs: 0, arrives: 200, terminals: (nil, "N"))
        let next = flight(sea, lhr, departs: 280, arrives: 900, terminals: ("S", nil))
        let connection = Connection.find(in: [first, next])[0]
        #expect(connection.isInternational && connection.changesTerminal)
        #expect(connection.suggestedMinimum == 90 * 60)
        #expect(connection.risk == .tight)
    }

    @Test func aDelayShowsAsMissedRatherThanVanishing() {
        var first = flight(anc, sea, departs: 0, arrives: 200)
        first.destination.times.estimated = Date(timeIntervalSince1970: 400 * 60)
        let next = flight(sea, anc, departs: 300, arrives: 500)
        #expect(Connection.find(in: [first, next]).map(\.risk) == [.missed])
    }

    @Test func ignoresLongStaysAndCancellations() {
        let first = flight(anc, sea, departs: 0, arrives: 200)
        #expect(Connection.find(in: [first, flight(sea, anc, departs: 2000, arrives: 2200)]).isEmpty)
        var cancelled = flight(sea, anc, departs: 300, arrives: 500)
        cancelled.status = .cancelled
        #expect(Connection.find(in: [first, cancelled]).isEmpty)
        #expect(Connection.find(in: [first, flight(anc, sea, departs: 300, arrives: 500)]).isEmpty)
    }
}
