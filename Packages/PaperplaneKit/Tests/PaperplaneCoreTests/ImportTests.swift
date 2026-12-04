import Foundation
import Testing

@testable import PaperplaneCore

private let database = AirportDatabase.bundled
private func utc(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }
/// A made-up pass following the Resolution 792 layout.
private let pass = "M1TEST/PASSENGER      EABC123 ANCSEAAS 0065 344Y012C0001 100"

struct BoardingPassTests {
    @Test func readsMandatoryFields() throws {
        let leg = try #require(BoardingPass.parse(pass)?.first)
        #expect(leg.bookingReference == "ABC123")
        #expect(leg.origin == "ANC" && leg.destination == "SEA")
        #expect(leg.carrier == "AS" && leg.flightNumber == "65")
        #expect(leg.dayOfYear == 344)
        #expect(leg.seat == "12C")
    }

    @Test func readsSecondLegAfterConditionalData() throws {
        let two =
            "M2TEST/PASSENGER      EABC123 ANCSEAAS 0065 344Y012C0001 104WXYZ"
            + "ABC123 SEASFOAS 0300 345Y001A0002 100"
        let legs = try #require(BoardingPass.parse(two))
        #expect(legs.map(\.destination) == ["SEA", "SFO"])
        #expect(legs[1].flightNumber == "300")
    }

    @Test func rejectsOtherText() {
        #expect(BoardingPass.parse("https://example.com/a/very/long/url/that/is/not/a/boarding/pass/at/all") == nil)
        #expect(BoardingPass.parse("M1") == nil)
    }

    @Test func picksTheNearestYear() {
        let candidates = BoardingPass.candidates(from: pass, now: utc("2027-01-02T00:00:00Z"))
        #expect(candidates.first?.day == utc("2026-12-10T00:00:00Z"))
        #expect(candidates.first?.number == "AS65")
    }

    @Test func draftGuessesMissingTimes() throws {
        let candidate = try #require(BoardingPass.candidates(from: pass, now: utc("2026-12-01T00:00:00Z")).first)
        let result = candidate.draft(using: database)
        #expect(result.timesAreGuessed)
        let flight = try #require(result.draft.makeFlight())
        #expect(flight.departureTime == utc("2026-12-10T21:00:00Z"))  // noon in Anchorage
        #expect((3...4).contains((flight.duration ?? 0) / 3600))
    }

    @Test func walletPass() throws {
        let url = Bundle.module.url(forResource: "sample", withExtension: "pkpass", subdirectory: "Fixtures")!
        let found = WalletPass.candidates(from: try Data(contentsOf: url))
        #expect(found.first?.number == "AS65")
        #expect(found.first?.departure == .instant(utc("2026-12-10T17:00:00Z")))
        #expect(WalletPass.candidates(from: Data("not a zip".utf8)).isEmpty)
    }

    @Test func truncatedArchivesDontCrash() throws {
        let url = Bundle.module.url(forResource: "sample", withExtension: "pkpass", subdirectory: "Fixtures")!
        let data = try Data(contentsOf: url)
        for length in stride(from: 0, to: data.count, by: 7) {
            _ = WalletPass.candidates(from: Data(data.prefix(length)))
            _ = WalletPass.candidates(from: Data(data.suffix(length)))
        }
    }
}

struct ImportExportTests {
    private func flight() -> Flight {
        var draft = FlightDraft()
        draft.number = "AS65"
        draft.origin = database.airport(code: "ANC")
        draft.destination = database.airport(code: "SEA")
        draft.departureWall = utc("2026-12-10T08:00:00Z")
        draft.arrivalWall = utc("2026-12-10T12:30:00Z")
        return draft.makeFlight()!
    }

    @Test func detectsOnlyClearFlights() {
        func detect(_ text: String) -> String? {
            FlightDetector.detect(in: text, airports: database).map { "\($0.number) \($0.origin) \($0.destination)" }
        }
        #expect(detect("Flight AS 65 ANC → SEA") == "AS65 ANC SEA")
        #expect(detect("Anchorage (ANC) to Seattle (SEA), flight AS65") == "AS65 ANC SEA")
        #expect(detect("Lunch with the CEO - FYI") == nil)
        #expect(detect("ANC-SEA planning meeting") == nil)
        #expect(detect("Project B2 review") == nil)
    }

    @Test func calendarRoundTrip() throws {
        let original = flight()
        let text = Exporter.iCalendar([
            ExportItem(flight: original, notes: "Seat 12C, window; yes\n" + String(repeating: "x", count: 120))
        ])
        #expect(text.split(separator: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        let found = try #require(ICSImporter.candidates(from: text, airports: database).first)
        let imported = try #require(found.draft(using: database).draft.makeFlight())
        #expect(imported.departureTime == original.departureTime)
        #expect(imported.arrivalTime == original.arrivalTime)
        #expect(found.duplicates(original, using: database))
    }

    @Test func calendarTimeZones() {
        #expect(
            ICSImporter.moment("20261210T080000", zone: "America/Anchorage") == .instant(utc("2026-12-10T17:00:00Z")))
        #expect(ICSImporter.moment("20261210T080000", zone: nil) == .wall(utc("2026-12-10T08:00:00Z")))
        #expect(ICSImporter.moment("20261210", zone: nil) == nil)
    }

    @Test func csvQuoting() {
        let rows = [["a,b", "say \"hi\"", "two\nlines", ""]]
        #expect(CSV.parse(rows.map(CSV.line).joined(separator: "\r\n")) == rows)
        #expect(CSV.parse("a,b\r\nc,d\r\n") == [["a", "b"], ["c", "d"]])
    }

    @Test func csvRoundTripKeepsNotes() throws {
        let text = Exporter.csv([ExportItem(flight: flight(), notes: "=SUM(A1), seat")])
        #expect(text.contains("'=SUM"))
        let found = try #require(CSVImporter.candidates(from: text).first)
        #expect(found.notes == "=SUM(A1), seat")
        #expect(found.draft(using: database).draft.makeFlight()?.departureTime == flight().departureTime)
    }

    @Test func flightLogWithLocalTimes() throws {
        let text = """
            Date,Flight number,From,To,Dep time,Arr time,Registration
            2026-03-01,AS 100,Anchorage / Ted Stevens (ANC/PANC),Seattle / Tacoma (SEA/KSEA),23:30:00,04:00:00,N1
            bad row
            """
        let found = CSVImporter.candidates(from: text)
        #expect(found.count == 1)
        let made = try #require(found[0].draft(using: database).draft.makeFlight())
        #expect(made.number == "AS100")
        #expect((made.duration ?? 0) == 3.5 * 3600)
        #expect(CSVImporter.candidates(from: "x,y\n1,2").isEmpty)
    }

    @Test func kmlFollowsGreatCircle() {
        let f = flight()
        let path = f.origin.airport.coordinate.greatCircle(to: f.destination.airport.coordinate)
        #expect(path.count == 65)
        let length = zip(path, path.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        #expect(abs(length - f.distance) < f.distance * 0.001)
        #expect(Exporter.kml([ExportItem(flight: f)]).contains("<name>AS65 ANC-SEA</name>"))
    }

    @Test func stats() {
        let one = flight()
        var cancelled = flight()
        cancelled.status = .cancelled
        let now = utc("2027-01-01T00:00:00Z")
        let stats = FlightStats([one, one, cancelled], now: now)
        #expect(stats.flights.count == 2)
        #expect(stats.airTime == 7 * 3600)
        #expect(stats.countries == ["US"])
        #expect(stats.airlines == [.init(name: "AS", count: 2)])
        #expect(stats.routes.first?.name == "ANC – SEA")
        #expect(stats.monthly[11] == 2)
        #expect(FlightStats([one], year: 2025, now: now).flights.isEmpty)
        #expect(FlightStats([one], now: utc("2026-01-01T00:00:00Z")).flights.isEmpty)
        #expect(FlightStats.years([one], now: now) == [2026])
    }

    @Test func emergenciesAndWatchlist() throws {
        var state = sample()
        state.squawk = "7700"
        #expect(state.emergency == .general)
        state.onGround = true
        #expect(state.emergency == nil)
        var list = Watchlist()
        list.add(WatchedAircraft(icao24: state.id, label: "Mine"))
        list.add(WatchedAircraft(icao24: state.id, label: "Renamed", group: "Fleet"))
        #expect(Watchlist(json: list.json) == list)
        #expect(list.items.count == 1 && list.grouped.first?.group == "Fleet")
        #expect(Watchlist(json: "garbage").items.isEmpty)
    }
}
