import Foundation
import PaperplaneCore

/// Looks at followed flights when they are due, records what is seen, and notes what has changed.
public actor Poller {
    private let store: Store
    private let history: History
    private let provider: any FlightDataProvider
    private let tracker: FlightTracker
    private let info: any AirportInfoSource
    private let airports: AirportDatabase
    private let recordRegion: BoundingBox?
    private let recordInterval: TimeInterval
    private var recorded: Date?
    private var maintained: Date?
    private let alerts: AlertWebhook?
    private var health = Health()
    /// What happened in the round under way.
    private var problem: String?
    private var succeeded = false
    public private(set) var lastCheck: Date?
    public private(set) var lastError: String?

    public init(
        store: Store, history: History, provider: any FlightDataProvider, directory: any RouteDirectory,
        info: any AirportInfoSource, airports: AirportDatabase = .bundled, recordRegion: BoundingBox? = nil,
        recordInterval: TimeInterval = 300, alerts: AlertWebhook? = nil
    ) {
        self.alerts = alerts
        self.store = store
        self.history = history
        self.provider = provider
        tracker = FlightTracker(provider: provider, directory: directory)
        self.info = info
        self.airports = airports
        self.recordRegion = recordRegion
        self.recordInterval = recordInterval
    }

    /// How long to leave between looks at a flight in the air or about to be. Nil when there's nothing to look for.
    static func trackingInterval(_ flight: Flight, watch: Watch, now: Date) -> TimeInterval? {
        guard flight.isLiveTrackable(at: now), watch.observation.landed == nil else { return nil }
        let departure = flight.departureTime ?? now
        let arrival = watch.observation.estimatedArrival ?? flight.arrivalTime ?? now
        // Close watching around the two moments that matter. The feeds allow only a few hundred requests a day.
        let nearDeparture = watch.observation.departed == nil && abs(now.timeIntervalSince(departure)) < 20 * 60
        let nearArrival = abs(arrival.timeIntervalSince(now)) < 30 * 60
        return nearDeparture || nearArrival ? 120 : 360
    }

    static func predictionInterval(_ flight: Flight, watch: Watch, now: Date) -> TimeInterval? {
        guard flight.status != .cancelled, watch.observation.departed == nil,
            let departure = flight.origin.times.scheduled ?? flight.departureTime, departure > now,
            departure.timeIntervalSince(now) <= 86_400
        else { return nil }
        return departure.timeIntervalSince(now) <= 3 * 3600 ? 900 : 3600
    }

    /// Does whatever is due. Call it every half minute or so.
    public func tick(now: Date) async {
        problem = nil
        succeeded = false
        for (id, synced, before) in await store.liveFlights() {
            let flight = synced.flight
            var watch = before
            var events: [ServerEvent] = []
            var outcome: Outcome?
            var changed = false

            if let interval = Self.predictionInterval(flight, watch: watch, now: now),
                watch.predicted.map({ now.timeIntervalSince($0) >= interval }) ?? true
            {
                events += await predict(flight, id: id, watch: &watch, now: now)
                changed = true
            }

            if let interval = Self.trackingInterval(flight, watch: watch, now: now),
                watch.checked.map({ now.timeIntervalSince($0) >= interval }) ?? true
            {
                do {
                    let state = try await tracker.aircraft(for: flight)
                    let found = FlightDiff.observe(
                        &watch, flight: flight, state: state, airports: airports, now: now)
                    events += found.events
                    if let delay = found.departureDelay {
                        outcome = Outcome(
                            number: flight.number, predicted: watch.forecast?.delay, observed: delay, time: now)
                    }
                    if let state { try await history.record(state, flight: id) }
                    worked(now)
                } catch {
                    // Wait the usual time before trying again, so that a failing feed isn't hammered.
                    watch.checked = now
                    failed("\(flight.number): \(error)")
                }
                changed = true
            }

            if changed {
                do {
                    try await store.record(watch, events: events, outcome: outcome, for: id, checking: synced)
                } catch {
                    failed("Saving: \(error)")
                }
            }
        }
        await checkConnections(now: now)
        await recordTraffic(now: now)
        await maintain(now: now)
        // A round with nothing to do says nothing either way.
        guard problem != nil || succeeded else { return }
        if problem == nil { lastError = nil }
        if let message = health.note(problem: problem, now: now) {
            await alerts?.send(message)
        }
    }

    private func worked(_ now: Date) {
        succeeded = true
        lastCheck = now
    }

    private func failed(_ message: String) {
        problem = message
        lastError = message
    }

    private func predict(_ flight: Flight, id: UUID, watch: inout Watch, now: Date) async -> [ServerEvent] {
        watch.predicted = now
        var inputs = DelayPredictor.Inputs()
        inputs.pastDelays = await store.pastDelays(number: flight.number)
        // Any source that doesn't answer is simply left out of the estimate.
        if flight.isInboundTrackable(at: now) {
            inputs.inbound = (try? await tracker.inbound(for: flight, now: now)) ?? .notSeen
        }
        let origin = flight.origin.airport
        let destination = flight.destination.airport
        if let code = origin.iata, origin.country == "US" {
            inputs.originNotices = (try? await info.notices(iata: code)) ?? []
        }
        if let code = destination.iata, destination.country == "US" {
            inputs.destinationNotices = (try? await info.notices(iata: code)) ?? []
        }
        if let code = origin.icao, let metar = try? await info.metar(icao: code) {
            inputs.originWeather = metar.category
        }
        guard let prediction = DelayPredictor.predict(flight, inputs: inputs, now: now) else { return [] }
        watch.observation.prediction = prediction
        watch.forecast = prediction
        var events: [ServerEvent] = []
        if prediction.delay >= 20 * 60 && prediction.delay - watch.announcedDelay >= 20 * 60 {
            watch.announcedDelay = prediction.delay
            events.append(
                ServerEvent(
                    flightID: id, time: now, kind: .delayExpected, title: "\(flight.number) may be delayed",
                    detail: "About \(Int(prediction.delay / 60)) minutes. \(prediction.reasons.first ?? "")"))
        }
        if let departure = flight.departureTime, departure.timeIntervalSince(now) < 6 * 3600 {
            for notice in inputs.originNotices + inputs.destinationNotices
            where notice.kind == .groundStop || notice.kind == .groundDelay {
                guard watch.announced.insert("\(notice.airport) \(notice.title)").inserted else { continue }
                events.append(
                    ServerEvent(
                        flightID: id, time: now, kind: .airportNotice, title: "\(notice.airport): \(notice.title)",
                        detail: "Reported by the FAA before \(flight.number)."))
            }
        }
        return events
    }

    /// A connection that the latest estimates leave too little time for.
    private func checkConnections(now: Date) async {
        let followed = await store.liveFlights()
        var adjusted: [Flight] = []
        for (id, synced, watch) in followed {
            var flight = synced.flight
            flight.id = id
            if let departed = watch.observation.departed {
                flight.origin.times.actual = flight.origin.times.actual ?? departed
            } else if let delay = watch.observation.prediction?.delay, delay > 0,
                let scheduled = flight.origin.times.scheduled, flight.origin.times.estimated == nil
            {
                flight.origin.times.estimated = scheduled.addingTimeInterval(delay)
            }
            if let arrival = watch.observation.landed ?? watch.observation.estimatedArrival {
                flight.destination.times.estimated = arrival
            }
            adjusted.append(flight)
        }
        for connection in Connection.find(in: adjusted) where connection.risk != .comfortable {
            guard let departure = connection.outbound.departureTime, departure > now,
                departure.timeIntervalSince(now) < 86_400,
                let entry = followed.first(where: { $0.id == connection.outbound.id }),
                !entry.watch.announced.contains("connection \(connection.risk.rawValue)")
            else { continue }
            var watch = entry.watch
            watch.announced.insert("connection \(connection.risk.rawValue)")
            let minutes = Int(connection.layover / 60)
            let event = ServerEvent(
                flightID: entry.id, time: now, kind: .connectionAtRisk,
                title: connection.risk == .missed
                    ? "Connection to \(connection.outbound.number) looks missed"
                    : "Tight connection to \(connection.outbound.number)",
                detail: connection.risk == .missed
                    ? "\(connection.inbound.number) is expected after it leaves."
                    : "About \(minutes) minutes at \(connection.airport.code).")
            do {
                try await store.record(watch, events: [event], outcome: nil, for: entry.id, checking: entry.flight)
            } catch {
                failed("Saving: \(error)")
            }
        }
    }

    private func recordTraffic(now: Date) async {
        guard let region = recordRegion, recorded.map({ now.timeIntervalSince($0) >= recordInterval }) ?? true else {
            return
        }
        recorded = now
        do {
            let snapshot = try await provider.snapshot(in: region)
            try await history.record(HistoryFrame(time: now, aircraft: snapshot.aircraft.map(HistoryAircraft.init)))
            worked(now)
        } catch {
            failed("Recording traffic: \(error)")
        }
    }

    private func maintain(now: Date) async {
        guard maintained.map({ now.timeIntervalSince($0) >= 3600 }) ?? true else { return }
        maintained = now
        await history.prune(now: now)
        do {
            try await store.backUp(now: now)
        } catch {
            failed("Backup: \(error)")
        }
    }

    public func run(every interval: Duration = .seconds(30)) async {
        while !Task.isCancelled {
            await tick(now: .now)
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
        }
    }
}
