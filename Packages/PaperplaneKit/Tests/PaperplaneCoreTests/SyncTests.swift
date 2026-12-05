import Foundation
import Testing

@testable import PaperplaneCore

private func sample(_ number: String = "AS65") -> Flight {
    let airports = AirportDatabase.bundled
    return Flight(
        number: number,
        origin: FlightEndpoint(
            airport: airports.airport(code: "ANC")!,
            // A fraction of a second, which doesn't survive the trip to the server.
            times: FlightTimes(scheduled: Date(timeIntervalSince1970: 1_800_000_000.25))),
        destination: FlightEndpoint(airport: airports.airport(code: "SEA")!))
}

@Test func onlyWhatChangedIsSent() throws {
    let flight = sample()
    var state = SyncState()
    var local = [flight.id: SyncFlight(flight: flight)]
    #expect(state.request(for: local).changes.map(\.base) == [nil])

    // The server echoes it back as it received it.
    let echoed = try ServerAPI.decoder().decode(SyncFlight.self, from: ServerAPI.encoder().encode(local[flight.id]))
    let updates = state.apply(
        SyncResponse(serverID: "a", revision: 1, records: [SyncRecord(id: flight.id, revision: 1, value: echoed)]),
        sent: local, current: local)
    #expect(updates.isEmpty)
    #expect(state.request(for: local).changes.isEmpty)

    local[flight.id]?.notes = "gate moved"
    #expect(state.request(for: local).changes.map(\.base) == [1])
    #expect(state.request(for: [:]).changes.map(\.value) == [nil])
}

@Test func anEditMadeWhileSyncingIsNotOverwritten() {
    let flight = sample()
    let sent = [flight.id: SyncFlight(flight: flight, notes: "before")]
    let current = [flight.id: SyncFlight(flight: flight, notes: "typed meanwhile")]
    var state = SyncState()
    let updates = state.apply(
        SyncResponse(
            serverID: "a", revision: 4,
            records: [SyncRecord(id: flight.id, revision: 4, value: SyncFlight(flight: flight, notes: "theirs"))]),
        sent: sent, current: current)
    #expect(updates.isEmpty)
    #expect(state.request(for: current).changes.map(\.base) == [4])
}

@Test func anotherServerStartsAfresh() {
    let flight = sample()
    var state = SyncState()
    state.serverID = "old"
    state.known = [flight.id: SyncState.Known(revision: 9, value: SyncFlight(flight: flight))]
    let local = [flight.id: SyncFlight(flight: flight)]
    let updates = state.apply(
        SyncResponse(serverID: "new", revision: 0, records: []), sent: local, current: local)
    #expect(updates.isEmpty)
    // Sent again as something the new server has never had.
    #expect(state.request(for: local).changes.map(\.base) == [nil])
}

@Test func serverAddressesAreTidied() {
    #expect(ServerClient.address(from: " paper.example/ ")?.absoluteString == "https://paper.example")
    #expect(ServerClient.address(from: "http://192.168.1.5:8787")?.port == 8787)
    for bad in ["", "ftp://x", "https://user:pw@host", "https://host/?token=1", "http://"] {
        #expect(ServerClient.address(from: bad) == nil)
    }
}
