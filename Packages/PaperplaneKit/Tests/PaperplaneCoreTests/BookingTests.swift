import CoreGraphics
import Foundation
import Testing

@testable import PaperplaneCore

struct BookingTests {
    private var database: AirportDatabase { .bundled }

    private func draft() -> FlightDraft {
        var draft = FlightDraft()
        draft.number = "AS65"
        draft.origin = database.airport(code: "ANC")
        draft.destination = database.airport(code: "SEA")
        draft.departureWall = Date(timeIntervalSince1970: 1_800_000_000)
        draft.arrivalWall = draft.departureWall.addingTimeInterval(4 * 3600)
        return draft
    }

    @Test func bookingSurvivesSavingAndEditing() throws {
        var draft = draft()
        #expect(draft.makeFlight()?.booking == nil)
        draft.seat = " 12a "
        draft.confirmationCode = "abc123"
        draft.cabin = .business
        draft.tags = "work, Work, , family"
        let flight = try #require(draft.makeFlight())
        #expect(
            flight.booking
                == Booking(seat: "12A", confirmationCode: "ABC123", cabin: .business, tags: ["work", "family"]))
        #expect(FlightDraft(editing: flight).makeFlight() == flight)
        #expect(!flight.shareText.contains("ABC123"))
    }

    @Test func flightsSavedWithoutNewFieldsStillDecode() throws {
        let flight = try #require(draft().makeFlight())
        var object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(flight)) as? [String: Any])
        object["booking"] = nil
        let decoded = try JSONDecoder().decode(Flight.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded == flight)
    }

    @Test func aLateDepartureMovesTheArrivalUntilItIsGiven() throws {
        var draft = draft()
        let planned = try #require(draft.makeFlight())
        draft.departureEstimatedWall = draft.departureWall.addingTimeInterval(5 * 3600)
        let late = try #require(draft.makeFlight())
        #expect(late.origin.times.delay == TimeInterval(5 * 3600))
        #expect(late.arrivalTime == planned.arrivalTime?.addingTimeInterval(5 * 3600))
        #expect(late.destination.times.estimated == nil)
        draft.arrivalActualWall = draft.arrivalWall
        #expect(draft.problems == [.updatedTimesOutOfOrder])
        draft.departureEstimatedWall = nil
        #expect(draft.makeFlight()?.destination.times.actual == planned.arrivalTime)
    }

    @Test func exportsAndReimportsEverything() throws {
        var draft = draft()
        draft.seat = "1A"
        draft.cabin = .premiumEconomy
        draft.confirmationCode = "ZZ9"
        draft.tags = "a, b"
        draft.departureGate = "C4"
        draft.departureActualWall = draft.departureWall.addingTimeInterval(600)
        let flight = try #require(draft.makeFlight())
        let candidate = try #require(CSVImporter.candidates(from: Exporter.csv([ExportItem(flight: flight)])).first)
        let back = try #require(candidate.draft(using: database).draft.makeFlight())
        #expect(back.booking == flight.booking)
        #expect(back.origin == flight.origin)
        #expect(back.destination.times == flight.destination.times)
    }

    @Test func readsAFlightyStyleExport() throws {
        let log = """
            Flight Flighty ID,Airline,Flight,From,To,Dep Terminal,Dep Gate,Arr Terminal,Arr Gate,Canceled,Take off (Scheduled),Take off (Actual),Landing (Scheduled),Landing (Actual),Tail Number,Seat,Cabin Class,Notes
            x,ASA,65,ANC,SEA,N,C4,,D2,false,2026-03-01T08:00,2026-03-01T08:20,2026-03-01T12:30,,N619AS,12A,BUSINESS,hi
            """
        let candidate = try #require(CSVImporter.candidates(from: log).first)
        #expect(candidate.number == "ASA65" && candidate.registration == "N619AS" && !candidate.isCancelled)
        let flight = try #require(candidate.draft(using: database).draft.makeFlight())
        #expect(flight.origin.gate == "C4" && flight.destination.gate == "D2")
        #expect(flight.origin.times.delay == 1200)
        #expect(flight.booking?.cabin == .business && flight.booking?.seat == "12A")
    }

    @Test func makesAPrintableLog() throws {
        let flight = try #require(draft().makeFlight())
        let data = PDFExporter.pdf(Array(repeating: ExportItem(flight: flight), count: PDFExporter.rowsPerPage + 1))
        let provider = try #require(CGDataProvider(data: data as CFData))
        #expect(CGPDFDocument(provider)?.numberOfPages == 2)
        #expect(PDFExporter.pdf([]).starts(with: Data("%PDF".utf8)))
    }

    @Test func filtersByAirportAndReadsElevation() throws {
        let anchorage = try #require(database.airport(code: "ANC"))
        #expect(abs(try #require(anchorage.elevation) - 46.3) < 1)
        var filter = AircraftFilter()
        filter.airport = anchorage
        func state(_ meters: Double) -> AircraftState {
            AircraftState(
                aircraft: Aircraft(icao24: ICAO24("abc123")!),
                coordinate: anchorage.coordinate.moved(by: meters, bearing: 0), positionTime: .now, source: .mock)
        }
        #expect(filter.matches(state(10_000)) && !filter.matches(state(80_000)))
    }

    @Test func decodesAnAddressByTailNumber() throws {
        let json = #"{"response":{"aircraft":{"mode_s":"A83C2B","registration":"N619AS"}}}"#
        #expect(try ADSBDBDirectory.decodeAddress(Data(json.utf8)) == ICAO24("a83c2b"))
    }
}

struct GlanceDetailTests {
    private func glance(departing: Date, gate: String? = nil, estimated: Date? = nil) throws -> GlanceFlight {
        let anchorage = try #require(AirportDatabase.bundled.airport(code: "ANC"))
        let seattle = try #require(AirportDatabase.bundled.airport(code: "SEA"))
        let flight = Flight(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, number: "AS65",
            origin: FlightEndpoint(
                airport: anchorage, times: FlightTimes(scheduled: departing, estimated: estimated), gate: gate),
            destination: FlightEndpoint(
                airport: seattle, times: FlightTimes(scheduled: departing.addingTimeInterval(10_800))))
        return try #require(GlanceFlight(flight))
    }

    @Test func describesPhaseDelayAndChanges() throws {
        let leaves = Date(timeIntervalSince1970: 1_800_000_000)
        let planned = try glance(departing: leaves)
        let late = try glance(departing: leaves, estimated: leaves.addingTimeInterval(4500))
        #expect(planned.delayText == nil)
        #expect(late.delayText == "1h 15m late")
        #expect(planned.phase(at: leaves.addingTimeInterval(-7200)) == "Scheduled")
        #expect(planned.phase(at: leaves.addingTimeInterval(-60)) == "Boarding")
        #expect(planned.phase(at: leaves.addingTimeInterval(60)) == "In flight")
        #expect(planned.phase(at: leaves.addingTimeInterval(20_000)) == "Landed")
        #expect(GlanceFlight.changes(from: [planned], to: [planned]).isEmpty)
        #expect(GlanceFlight.changes(from: [], to: [planned]).isEmpty)
        #expect(GlanceFlight.changes(from: [planned], to: [late]) == [late])
        #expect(try GlanceFlight.changes(from: [planned], to: [glance(departing: leaves, gate: "C4")]).count == 1)
    }

    @Test func framesRoutesAcrossTheDateLine() {
        let route = RouteRegion(
            from: Coordinate(latitude: 35.55, longitude: 139.78), to: Coordinate(latitude: 21.32, longitude: -157.92))
        #expect(route.longitudeSpan < 100)
        #expect(abs(route.center.longitude) > 150)
        let short = RouteRegion(
            from: Coordinate(latitude: 61.17, longitude: -149.99), to: Coordinate(latitude: 61.2, longitude: -149.8))
        #expect(short.latitudeSpan == 1)
    }

    @Test func readsWindAndTemperature() throws {
        let json =
            #"[{"icaoId":"PANC","lat":61.17,"lon":-150,"rawOb":"x","wdir":170,"wspd":6,"temp":-3.3},"#
            + #"{"icaoId":"PAMR","lat":61.2,"lon":-149.8,"rawOb":"y","wdir":"VRB","wspd":0}]"#
        let stations = try PublicMapLayers.decodeStations(Data(json.utf8))
        #expect(stations[0].conditions(units: .aviation) == "Wind 170° at 6 kt · -3 °C")
        #expect(stations[1].conditions(units: .aviation) == "Calm")
    }

    @Test func boardingPassFillsTheBooking() throws {
        let pass = "M1TEST/PASSENGER      EABC123 ANCSEAAS 0065 344Y012C0001 100"
        let candidate = try #require(BoardingPass.candidates(from: pass).first)
        #expect(candidate.booking == Booking(seat: "12C", confirmationCode: "ABC123", cabin: .economy))
    }
}

struct RegistryTests {
    @Test func describesAnAircraftByTailNumber() async throws {
        let tracker = FlightTracker(provider: MockProvider(count: 1), directory: MockRouteDirectory())
        #expect(try await tracker.registryEntry(registration: "N100PP")?.description != nil)
        #expect(try await tracker.registryEntry(registration: "N000XX") == nil)
        #expect(AircraftRecord(typeCode: "B739").description == "B739")
        #expect(AircraftRecord(manufacturer: "Boeing", model: "737-990ER").description == "Boeing 737-990ER")
        #expect(AircraftRecord().description == nil)
    }
}
