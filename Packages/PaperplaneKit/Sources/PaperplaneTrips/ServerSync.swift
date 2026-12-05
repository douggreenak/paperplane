import Foundation
import Observation
import PaperplaneCore
import SwiftData
import SwiftUI
import UserNotifications

/// Keeps this device's flights the same as the server's.
@MainActor
public enum ServerSync {
    static let key = "serverSync"

    static func state(in store: FlightStore) throws -> SyncState {
        // Kept beside the flights, so that it can never describe flights that aren't there: were it elsewhere, a store
        // that came up empty would look like everything had been deleted.
        guard let data = try store.cachedPayload(forKey: key) else { return SyncState() }
        return (try? ServerAPI.decoder().decode(SyncState.self, from: data)) ?? SyncState()
    }

    static func local(in store: FlightStore, known: SyncState) throws -> [UUID: SyncFlight] {
        var flights: [UUID: SyncFlight] = [:]
        for record in try store.flights() {
            if let flight = try? record.flight() {
                flights[flight.id] = SyncFlight(flight: flight, notes: record.notes, tripName: record.trip?.name)
            } else if let before = known.known[record.flightID] {
                // Unreadable isn't deleted.
                flights[record.flightID] = before.value
            }
        }
        return flights
    }

    static func apply(_ updates: [UUID: SyncFlight?], to store: FlightStore) throws {
        for (id, value) in updates {
            guard let value else {
                try store.unfollow(id: id)
                continue
            }
            var flight = value.flight
            flight.id = id
            try store.follow(flight)
            try store.setNotes(value.notes, flight: id)
            if let name = value.tripName {
                let trip = try store.trips().first { $0.name == name } ?? store.createTrip(named: name)
                try store.assign(flight: id, to: trip)
            } else {
                try store.assign(flight: id, to: nil)
            }
        }
    }

    public static func run(client: ServerClient, store: FlightStore) async throws {
        // A second round is needed when the server turns out to be a different one.
        for _ in 0..<2 {
            var state = try state(in: store)
            let before = state.serverID
            let sent = try local(in: store, known: state)
            let response = try await client.sync(state.request(for: sent))
            try Task.checkCancellation()
            let updates = state.apply(response, sent: sent, current: try local(in: store, known: state))
            try apply(updates, to: store)
            try store.cache(try ServerAPI.encoder().encode(state), forKey: key, expiresAt: .distantFuture)
            if before == nil || before == response.serverID { return }
        }
    }
}

/// The server the user has set up, and what it last said.
@MainActor
@Observable
public final class ServerAccount {
    public static let shared = ServerAccount()
    private static let addressKey = "serverAddress"

    public private(set) var address: String
    public private(set) var client: ServerClient?
    public private(set) var lastSynced: Date?
    public private(set) var problem: String?
    public private(set) var observations: [UUID: FlightObservation] = [:]
    public private(set) var events: [ServerEvent] = []
    private var isRunning = false
    private var wasAskedAgain = false
    private var pending: Task<Void, Never>?
    private var lastStarted = Date.distantPast

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.addressKey) ?? ""
        address = saved
        if let url = ServerClient.address(from: saved), let token = ServerCredentials.token() {
            client = ServerClient(baseURL: url, token: token)
        }
    }

    /// Checks the address and token against the server before keeping them.
    func connect(address raw: String, token: String) async -> String? {
        guard let url = ServerClient.address(from: raw) else { return "That isn't a web address." }
        let candidate = ServerClient(baseURL: url, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            _ = try await candidate.status()
        } catch ServerError.unauthorized {
            return "The server refused the token."
        } catch {
            return "No Paperplane server answered there."
        }
        guard ServerCredentials.setToken(token.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return "The token couldn't be saved in the keychain."
        }
        address = url.absoluteString
        UserDefaults.standard.set(address, forKey: Self.addressKey)
        client = candidate
        problem = nil
        return nil
    }

    /// Stops using the server. Flights stay on this device and on the server.
    func disconnect() {
        pending?.cancel()
        pending = nil
        wasAskedAgain = false
        ServerCredentials.setToken(nil)
        UserDefaults.standard.removeObject(forKey: Self.addressKey)
        address = ""
        client = nil
        lastSynced = nil
        problem = nil
        observations = [:]
        events = []
    }

    /// Syncs shortly, folding together requests that arrive meanwhile. The wait lets a run of edits finish, and keeps
    /// flights that are saved often from calling the server each time.
    func refreshSoon(store: FlightStore) {
        guard client != nil, pending == nil else { return }
        let wait = max(2, 15 - Date.now.timeIntervalSince(lastStarted))
        pending = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            pending = nil
            await refresh(store: store)
        }
    }

    func refresh(store: FlightStore) async {
        guard let client else { return }
        guard !isRunning else {
            wasAskedAgain = true
            return
        }
        isRunning = true
        lastStarted = .now
        defer {
            isRunning = false
            if wasAskedAgain {
                wasAskedAgain = false
                refreshSoon(store: store)
            }
        }
        do {
            try await ServerSync.run(client: client, store: store)
            let seen = try await client.observations()
            let page = try await client.events(after: 0)
            // Disconnected or moved while waiting.
            guard self.client?.baseURL == client.baseURL else { return }
            observations = Dictionary(seen.map { ($0.flightID, $0) }, uniquingKeysWith: { first, _ in first })
            events = page.events
            await announce(page)
            lastSynced = .now
            problem = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch ServerError.unauthorized {
            problem = "The server refused the token."
        } catch {
            problem = "Couldn't reach your server."
        }
    }

    /// Notifies of events not seen before, if alerts are on. A server met for the first time is only caught up with.
    private func announce(_ page: EventPage) async {
        let defaults = UserDefaults.standard
        let isKnown = defaults.string(forKey: "serverEventsFrom") == page.serverID
        let last = defaults.integer(forKey: "serverLastEvent")
        defaults.set(page.serverID, forKey: "serverEventsFrom")
        defaults.set(page.latest, forKey: "serverLastEvent")
        guard isKnown, defaults.bool(forKey: "alertsEnabled") else { return }
        for event in page.events.filter({ $0.sequence > last }).suffix(5) {
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.body = event.detail
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "server.\(page.serverID).\(event.sequence)", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}

/// Syncs when the app comes forward, soon after flights change, and every few minutes while open.
public struct ServerRefresh: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var records: [FollowedFlight]

    public init() {}

    private struct Key: Equatable {
        var server: URL?
        var isActive: Bool
    }

    private var key: Key {
        Key(server: ServerAccount.shared.client?.baseURL, isActive: scenePhase != .background)
    }

    private var flights: Int {
        var hasher = Hasher()
        for record in records {
            hasher.combine(record.payload)
            hasher.combine(record.notes)
            hasher.combine(record.trip?.name)
        }
        return hasher.finalize()
    }

    public func body(content: Content) -> some View {
        content
            .task(id: key) {
                guard key.server != nil, key.isActive else { return }
                while !Task.isCancelled {
                    ServerAccount.shared.refreshSoon(store: FlightStore(context: context))
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            // A sync under way is left to finish: flights may be saved again before it does.
            .onChange(of: flights) {
                ServerAccount.shared.refreshSoon(store: FlightStore(context: context))
            }
    }
}
