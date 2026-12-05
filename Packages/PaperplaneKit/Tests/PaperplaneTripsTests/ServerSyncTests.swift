import Foundation
import PaperplaneCore
import SwiftData
import Testing

@testable import PaperplaneTrips

/// Answers each sync with the next prepared response and remembers what was asked.
private final class FakeServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [SyncResponse]
    private var received: [SyncRequest] = []
    var requests: [SyncRequest] { lock.withLock { received } }

    init(_ answers: [SyncResponse]) { self.answers = answers }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let body = try ServerAPI.decoder().decode(SyncRequest.self, from: request.httpBody ?? Data())
        let answer = lock.withLock {
            received.append(body)
            return answers.removeFirst()
        }
        return HTTPResponse(status: 200, body: try ServerAPI.encoder().encode(answer))
    }
}

@MainActor
@Test func flightsNotesAndTripsFollowTheServer() async throws {
    let airports = AirportDatabase.bundled
    let flight = Flight(
        number: "AS65",
        origin: FlightEndpoint(
            airport: airports.airport(code: "ANC")!,
            times: FlightTimes(scheduled: Date(timeIntervalSince1970: 1_800_000_000))),
        destination: FlightEndpoint(airport: airports.airport(code: "SEA")!))
    let theirs = SyncFlight(flight: flight, notes: "from the Mac", tripName: "Home")
    let server = FakeServer([
        SyncResponse(serverID: "a", revision: 1, records: [SyncRecord(id: flight.id, revision: 1, value: theirs)]),
        SyncResponse(serverID: "a", revision: 2, records: [SyncRecord(id: flight.id, revision: 2, value: nil)]),
    ])
    let client = ServerClient(baseURL: URL(string: "https://example.invalid")!, token: "t", transport: server)
    let container = try FlightStore.makeContainer(inMemory: true)
    let store = FlightStore(context: container.mainContext)

    try await ServerSync.run(client: client, store: store)
    let record = try #require(try store.record(for: flight.id))
    #expect(record.notes == "from the Mac")
    #expect(record.trip?.name == "Home")

    try await ServerSync.run(client: client, store: store)
    // What came from the server isn't sent back to it.
    #expect(server.requests.last?.changes.isEmpty == true)
    #expect(try store.flights().isEmpty)

    // A store that has nothing and remembers nothing asks for everything and deletes nothing.
    let empty = FakeServer([SyncResponse(serverID: "a", revision: 2, records: [])])
    let other = try FlightStore.makeContainer(inMemory: true)
    try await ServerSync.run(
        client: ServerClient(baseURL: client.baseURL, token: "t", transport: empty),
        store: FlightStore(context: other.mainContext))
    #expect(empty.requests.first?.changes.isEmpty == true)
    #expect(empty.requests.first?.since == 0)
}
