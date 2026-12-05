import Foundation
import Testing

@testable import PaperplaneCore

private let table = AirlineDatabase(
    tsv: """
        ASA\tAS\tAlaska Airlines\tALASKA\tUnited States\tANC,SEA\thttps://www.alaskaair.com\t60
        ASH\tYV\tMesa Airlines\tAIR SHUTTLE\tUnited States\t\t\t30
        BAW\tBA\tBritish Airways\tSPEEDBIRD\tUnited Kingdom\tLHR\t\t90
        OLD\tAS\tSomething Smaller\t\t\t\t\t2
        """)

@Test func airlinesAreFoundByEitherCodeAndSharedIATACodesGoToTheBetterKnown() {
    #expect(table.profile(code: "asa")?.airline.name == "Alaska Airlines")
    #expect(table.profile(code: "AS")?.airline.icao == "ASA")
    #expect(table.profile(code: "AS")?.hubs == ["ANC", "SEA"])
    #expect(table.profile(for: Airline(iata: "BA", name: "BA"))?.airline.radioCallsign == "SPEEDBIRD")
    // A recorded ICAO code is trusted over the IATA code.
    #expect(table.profile(for: Airline(iata: "AS", icao: "ZZZ", name: "Elsewhere")) == nil)
}

@Test func airlineSearchMatchesNamesCallsignsAndLaterWords() {
    #expect(table.search("alas").map(\.airline.icao) == ["ASA"])
    #expect(table.search("speedb").map(\.airline.icao) == ["BAW"])
    #expect(table.search("airlines").map(\.airline.icao) == ["ASA", "ASH"])
    #expect(table.search("AS").first?.airline.icao == "ASA")
    #expect(table.search("a").isEmpty)
}

@Test func flightsWrittenWithTheAirlineNameBecomeCallsigns() {
    #expect(table.callsigns(forFlight: "Alaska 65") == ["ASA65"])
    #expect(table.callsigns(forFlight: "British Airways 12") == ["BAW12"])
    #expect(table.callsigns(forFlight: "speedbird 5") == ["BAW5"])
    #expect(table.callsigns(forFlight: "AS 65").isEmpty)
    #expect(table.callsigns(forFlight: "Alaska").isEmpty)
    #expect(table.callsigns(forFlight: "Nobody Air 1").isEmpty)
}

@Test func bundledAirlineTableHasWellKnownAirlines() {
    let database = AirlineDatabase.bundled
    #expect(database.count > 800)
    #expect(database.profile(code: "AS")?.airline.icao == "ASA")
    #expect(database.profile(code: "BAW")?.airline.iata == "BA")
    #expect(database.profile(code: "DL")?.airline.icao == "DAL")
    #expect(database.profile(code: "UA")?.airline.icao == "UAL")
    #expect(database.profile(code: "LH")?.airline.icao == "DLH")
}

@Test func historyCountsOnlyThatAirlinesFlownFlightsAndTimedArrivals() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let anc = Airport(iata: "ANC", name: "Anchorage", coordinate: Coordinate(latitude: 61.17, longitude: -149.99))
    let sea = Airport(iata: "SEA", name: "Seattle", coordinate: Coordinate(latitude: 47.45, longitude: -122.31))
    func flight(_ number: String, daysAgo: Double, late: Double?, airline: Airline? = nil) -> Flight {
        let arrival = now.addingTimeInterval(-daysAgo * 86400)
        return Flight(
            airline: airline, number: number,
            origin: FlightEndpoint(airport: anc, times: FlightTimes(scheduled: arrival.addingTimeInterval(-10800))),
            destination: FlightEndpoint(
                airport: sea,
                times: FlightTimes(scheduled: arrival, actual: late.map { arrival.addingTimeInterval($0 * 60) })))
    }
    let alaska = Airline(iata: "AS", icao: "ASA", name: "Alaska Airlines")
    let history = AirlineHistory(
        [
            flight("AS65", daysAgo: 10, late: 40),
            flight("AS66", daysAgo: 5, late: -10, airline: alaska),
            flight("AS67", daysAgo: 3, late: nil),
            flight("DL1", daysAgo: 2, late: 0),
            flight("AS68", daysAgo: -2, late: nil),
        ], airline: alaska, now: now)
    #expect(history.flights.map(\.number) == ["AS67", "AS66", "AS65"])
    #expect(history.timed == 2)
    #expect(history.onTime == 1)
    #expect(history.averageDelay == TimeInterval(900))
}

@Test func airborneAircraftOfAnAirlineExcludeOthersAndThoseOnTheGround() async throws {
    let provider = MockProvider(center: Coordinate(latitude: 61.17, longitude: -149.99))
    let all = try await provider.snapshot(in: .world).aircraft
    let code = try #require(all.compactMap(\.callsign).compactMap(SearchTerm.airlineDesignator(inCallsign:)).first)
    let found = try await provider.aircraft(ofAirline: code).aircraft
    #expect(!found.isEmpty)
    #expect(found.allSatisfy { !$0.onGround && $0.callsign?.hasPrefix(code) == true })
}
