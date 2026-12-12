import Foundation
import Observation
import PaperplaneCore

/// Live traffic for the visible part of the map, plus details about the selected aircraft.
@MainActor
@Observable
public final class LiveMapModel {
    public private(set) var aircraft: [ICAO24: AircraftState] = [:]
    public private(set) var warning: String?
    public private(set) var lastUpdate: Date?
    public var selection: ICAO24? {
        didSet {
            guard selection != oldValue else { return }
            route = nil
            history = nil
            isFollowing = false
        }
    }
    public var filter = AircraftFilter()
    public var isFollowing = false
    /// What the user can see.
    public private(set) var viewport: BoundingBox
    /// What is being polled. Slightly larger than the viewport, so small pans cost no requests.
    public private(set) var region: BoundingBox
    /// Set to move the map.
    public private(set) var cameraTarget: CameraTarget?
    public private(set) var route: FlightRoute?

    /// Optional overlays. Empty unless switched on.
    public private(set) var stations: [StationWeather] = []
    public private(set) var hazards: [HazardArea] = []
    public private(set) var airspace: [AirspaceArea] = []
    public private(set) var boundaries: [ControlBoundary] = []
    public private(set) var airways: [AirwaySegment] = []
    public private(set) var radar: [ImageryCell] = []
    public private(set) var clouds: [ImageryCell] = []
    public private(set) var lightning: [ImageryCell] = []
    public private(set) var layerWarning: String?
    /// Gliders, ships and space stations, when switched on.
    public private(set) var others: [OtherContact] = []
    public private(set) var otherWarning: String?
    private let otherTraffic: (any OtherTrafficSource)?

    /// What has been seen this session.
    public private(set) var recorder = TrafficRecorder()
    /// The moment being replayed. Nil when showing live traffic.
    public var replayTime: Date? {
        didSet {
            if replayTime != nil && oldValue == nil {
                selection = nil
            }
        }
    }

    private var history: Track?
    private var hasLoaded = false
    private let layerSource: (any MapLayerSource)?
    private var trails: [ICAO24: Track] = [:]
    private let provider: any FlightDataProvider
    private let directory: (any RouteDirectory)?
    private let interval: TimeInterval
    /// Contacts not heard from for this long are removed.
    private let expiry: TimeInterval

    private static let padding = 1.2
    private static let trailLimit = 300

    public struct CameraTarget: Equatable, Sendable {
        public let id = UUID()
        public var region: BoundingBox
    }

    public init(
        provider: any FlightDataProvider,
        region: BoundingBox,
        directory: (any RouteDirectory)? = nil,
        layers: (any MapLayerSource)? = nil,
        otherTraffic: (any OtherTrafficSource)? = nil,
        interval: TimeInterval = 20,
        expiry: TimeInterval = 90
    ) {
        self.provider = provider
        self.directory = directory
        layerSource = layers
        self.otherTraffic = otherTraffic
        viewport = region
        self.region = region.scaled(by: Self.padding)
        self.interval = interval
        self.expiry = expiry
    }

    /// Seconds between redraws of the moving aircraft: about the time a jet takes to cross one point of screen, so
    /// zoomed-out maps aren't redrawn for movement nobody can see. Following and replay stay smooth.
    public var redrawInterval: TimeInterval {
        guard !isFollowing, replayTime == nil else { return 1 }
        let metersPerPoint = viewport.latitudeSpan * 111_000 / 800
        return min(5, max(1, (metersPerPoint / 250).rounded(.down)))
    }

    public var selected: AircraftState? {
        selection.flatMap { aircraft[$0] }
    }

    /// Aircraft passing the filter. The selection is always included.
    public var filtered: [AircraftState] {
        let shown = replayTime.map(recorder.aircraft(at:)) ?? Array(aircraft.values)
        guard filter.isActive else { return shown }
        return shown.filter { $0.id == selection || filter.matches($0) }
    }

    public func startReplay() {
        replayTime = recorder.span?.lowerBound
    }

    /// The selected aircraft's path: provider history plus what has been observed since.
    public var selectedTrail: Track? {
        guard let selection else { return nil }
        let observed = trails[selection] ?? Track(icao24: selection)
        let trail = history.map { observed.merged(with: $0) } ?? observed
        return trail.points.isEmpty ? nil : trail
    }

    public func updateViewport(_ visible: BoundingBox) {
        viewport = visible
        let zoomedFarIn = visible.latitudeSpan < region.latitudeSpan / 2
        if zoomedFarIn || !region.contains(visible) {
            region = visible.scaled(by: Self.padding)
        }
    }

    public func move(to center: Coordinate, latitudeSpan: Double = 2) {
        cameraTarget = CameraTarget(
            region: BoundingBox(center: center, latitudeSpan: latitudeSpan, longitudeSpan: latitudeSpan * 1.5))
    }

    /// Selects an aircraft that may be anywhere in the world and brings it into view.
    public func focus(on state: AircraftState) {
        record([state])
        selection = state.id
        move(to: state.coordinate)
    }

    /// Polls the current region until cancelled. Restart it when the region changes.
    public func run() async {
        // The first load starts at once. After that, let the map settle so that panning doesn't spend the budget.
        if hasLoaded {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
        }
        hasLoaded = true
        for await result in provider.updates(in: region, every: interval) {
            guard !Task.isCancelled else { return }
            apply(result)
        }
    }

    /// Fetches route and history for the selection. Both are extras: failures leave them empty.
    public func loadDetails() async {
        guard let selection, let state = aircraft[selection] else { return }
        let callsign = state.callsign
        async let foundRoute = lookUpRoute(callsign)
        async let foundHistory = try? provider.track(of: selection)
        let (found, history) = await (foundRoute, foundHistory)
        guard self.selection == selection, !Task.isCancelled else { return }
        self.route = Self.checked(found, at: state.coordinate)
        self.history = history
    }

    /// The listed route only when this aircraft could be flying it. Otherwise the right leg of the flight number
    /// from the usual schedules, or nothing, since a wrong route is worse than none.
    static func checked(_ route: FlightRoute?, at position: Coordinate) -> FlightRoute? {
        guard let route else { return nil }
        if route.isPlausible(for: position) { return route }
        guard let number = route.flightNumber, var leg = ScheduleDatabase.bundled.leg(of: number, at: position)
        else { return nil }
        leg.airline = route.airline
        return leg
    }

    private func lookUpRoute(_ callsign: String?) async -> FlightRoute? {
        guard let callsign, let directory else { return nil }
        return try? await directory.route(callsign: callsign)
    }

    // MARK: - Layers

    /// Widest view, in degrees of latitude, at which each local layer is fetched.
    static let stationSpan = 15.0
    static let airspaceSpan = 6.0
    static let airwaySpan = 6.0
    static let boundarySpan = 40.0

    /// Fetches the wanted overlays for the current region. A layer that fails leaves the others alone.
    public func loadLayers(_ wanted: MapLayers) async {
        guard let source = layerSource else { return }
        var problems: [String] = []
        let area = region

        if !wanted.weather {
            stations = []
        } else if area.latitudeSpan > Self.stationSpan * Self.padding {
            stations = []
            problems.append("Zoom in for airport weather")
        } else {
            do {
                stations = Self.thinned(try await source.stations(in: area), in: area)
            } catch {
                problems.append("Airport weather is unavailable")
            }
        }

        if !wanted.hazards {
            hazards = []
        } else {
            do {
                hazards = try await source.hazards(at: .now)
            } catch {
                problems.append("Weather hazards are unavailable")
            }
        }

        if !wanted.airspace {
            airspace = []
        } else if area.latitudeSpan > Self.airspaceSpan * Self.padding {
            airspace = []
            problems.append("Zoom in for airspace")
        } else {
            do {
                airspace = try await source.airspace(in: area)
            } catch {
                problems.append("Airspace is unavailable")
            }
        }

        if !wanted.boundaries {
            boundaries = []
        } else if area.latitudeSpan > Self.boundarySpan * Self.padding {
            boundaries = []
            problems.append("Zoom in for control boundaries")
        } else {
            do {
                boundaries = try await source.boundaries(in: area)
            } catch {
                problems.append("Control boundaries are unavailable")
            }
        }

        if !wanted.airways {
            airways = []
        } else if area.latitudeSpan > Self.airwaySpan * Self.padding {
            airways = []
            problems.append("Zoom in for airways")
        } else {
            do {
                airways = try await source.airways(in: area)
            } catch {
                problems.append("Airways are unavailable")
            }
        }

        if !wanted.radar {
            radar = []
        } else if area.hasRadarCoverage {
            do {
                radar = try await source.imagery(.radar, in: area)
            } catch {
                radar = []
                problems.append("Radar is unavailable")
            }
        } else {
            radar = []
            problems.append("No radar here: United States only")
        }

        if !wanted.clouds {
            clouds = []
        } else {
            do {
                clouds = try await source.imagery(.clouds, in: area)
            } catch {
                clouds = []
                problems.append("Cloud pictures are unavailable")
            }
        }

        if !wanted.lightning {
            lightning = []
        } else if area.hasCoverage(.lightning) {
            do {
                lightning = try await source.imagery(.lightning, in: area)
            } catch {
                lightning = []
                problems.append("Lightning data is unavailable")
            }
        } else {
            lightning = []
            problems.append("No lightning data here")
        }

        guard !Task.isCancelled else { return }
        layerWarning = problems.first
    }

    /// Hazards touching what's on screen.
    public var visibleHazards: [HazardArea] {
        hazards.filter { BoundingBox(enclosing: $0.polygon)?.intersects(viewport) == true }
    }

    /// Keeps one station per grid cell, so a wide view stays readable.
    static func thinned(_ stations: [StationWeather], in region: BoundingBox, divisions: Int = 8) -> [StationWeather] {
        var taken: Set<String> = []
        return stations.sorted { $0.id < $1.id }.filter {
            let x = Int(
                normalizedLongitude($0.coordinate.longitude - region.center.longitude)
                    / max(region.longitudeSpan, 0.001) * Double(divisions))
            let y = Int($0.coordinate.latitude / max(region.latitudeSpan, 0.001) * Double(divisions))
            return taken.insert("\(x) \(y)").inserted
        }
    }

    /// Fetches the wanted kinds of other traffic. A kind that fails leaves the rest alone.
    public func loadOtherTraffic(_ wanted: Set<OtherTrafficKind>) async {
        guard let source = otherTraffic else { return }
        var found: [OtherContact] = []
        var problem: String?
        let area = region
        for kind in OtherTrafficKind.allCases where wanted.contains(kind) {
            if kind == .ships && !area.hasShipCoverage {
                problem = problem ?? "No ship data here: Baltic and Finnish waters only"
                continue
            }
            do {
                found += try await source.contacts(kind, in: area)
            } catch is CancellationError {
                return
            } catch {
                let name =
                    switch kind {
                    case .gliders: "Glider"
                    case .ships: "Ship"
                    case .satellites: "Space station"
                    }
                problem = problem ?? "\(name) data is unavailable"
            }
        }
        guard !Task.isCancelled else { return }
        others = found
        otherWarning = problem
    }

    // MARK: - Search

    /// The feeds the map polls.
    var traffic: any FlightDataProvider { provider }

    /// Already-loaded aircraft whose identifiers contain the text. Costs no requests.
    public func loadedMatches(for text: String) -> [AircraftState] {
        let query = SearchTerm(text).text
        guard query.count >= 2 else { return [] }
        return aircraft.values
            .filter { state in
                [state.callsign, state.aircraft.registration, state.aircraft.typeCode, state.id.value.uppercased()]
                    .contains { $0?.uppercased().contains(query) == true }
            }
            .sorted { ($0.callsign ?? $0.id.value) < ($1.callsign ?? $1.id.value) }
    }

    /// Asks the feeds for matching aircraft anywhere, stopping at the first kind of lookup that finds some.
    public func searchWorldwide(for text: String) async throws -> [AircraftState] {
        let term = SearchTerm(text)
        var queries = term.directQueries
        if let flight = term.iataFlight, let directory {
            let callsigns = try await directory.airlines(code: flight.airline)
                .compactMap(\.icao)
                .map { AircraftQuery.callsign($0 + flight.number) }
            queries.insert(contentsOf: callsigns, at: 0)
        }
        // A flight written with the airline's name, such as "Alaska 65".
        queries.insert(contentsOf: AirlineDatabase.bundled.callsigns(forFlight: text).map { .callsign($0) }, at: 0)
        for query in queries {
            let found = try await provider.search(query)
            if !found.isEmpty { return found }
        }
        return []
    }

    /// Aircraft whose usual route is the one searched for. `unchecked` counts likely aircraft left unexamined to
    /// spare the lookup service.
    public func flights(on search: RouteSearch) async throws -> (found: [AircraftState], unchecked: Int) {
        guard let directory else { return ([], 0) }
        let snapshot = try await provider.snapshot(in: search.region)
        let candidates = search.candidates(in: snapshot.aircraft)
        var found: [AircraftState] = []
        for state in candidates.prefix(RouteSearch.lookupLimit) {
            try Task.checkCancellation()
            guard let callsign = state.callsign, let route = try await directory.route(callsign: callsign),
                search.matches(route)
            else { continue }
            found.append(state)
        }
        return (found, max(0, candidates.count - RouteSearch.lookupLimit))
    }

    /// Airlines for a two or three character code.
    public func airlines(matching text: String) async -> [Airline] {
        let code = SearchTerm(text).text
        guard (2...3).contains(code.count), let directory else { return [] }
        return (try? await directory.airlines(code: code)) ?? []
    }

    // MARK: - Emergencies and watchlist

    /// Loaded aircraft squawking an emergency code, regardless of filters.
    public var emergencies: [AircraftState] {
        aircraft.values.filter { $0.emergency != nil }.sorted { $0.id.value < $1.id.value }
    }

    private var announced: Set<ICAO24> = []

    /// Emergencies not returned by an earlier call. An aircraft is announced once per session.
    public func newEmergencies() -> [AircraftState] {
        emergencies.filter { announced.insert($0.id).inserted }
    }

    /// Emergency squawks anywhere the feeds can see. Costs one request per code.
    public func worldwideEmergencies() async throws -> [AircraftState] {
        var found: [ICAO24: AircraftState] = [:]
        for code in Emergency.allCases {
            for state in try await provider.search(.squawk(code.rawValue)) where state.emergency != nil {
                found[state.id] = state
            }
        }
        return found.values.sorted { $0.id.value < $1.id.value }
    }

    /// Finds a saved aircraft wherever it is. Nil when it isn't being received.
    public func locate(_ watched: WatchedAircraft) async throws -> AircraftState? {
        if let state = try await provider.state(of: watched.icao24) { return state }
        guard let registration = watched.registration else { return nil }
        return try await provider.search(.registration(registration)).first { $0.id == watched.icao24 }
    }

    /// An aircraft to watch, found by tail number among what's loaded, then the feeds, then the registry.
    /// Nil when nobody knows it.
    public func watchable(registration: String) async throws -> WatchedAircraft? {
        let wanted = registration.trimmingCharacters(in: .whitespaces).uppercased()
        guard !wanted.isEmpty else { return nil }
        func entry(_ id: ICAO24) -> WatchedAircraft { WatchedAircraft(icao24: id, registration: wanted, label: wanted) }
        if let state = aircraft.values.first(where: { $0.aircraft.registration?.uppercased() == wanted }) {
            return entry(state.id)
        }
        // The feeds only know aircraft that are transmitting; the registry also knows parked ones.
        let live = try? await provider.search(.registration(wanted)).first
        if let live { return entry(live.id) }
        return try await directory?.address(registration: wanted).map(entry)
    }

    // MARK: - About

    /// Registry and airline details. Fails only if the registry can't be reached.
    public func about(_ state: AircraftState) async throws -> (record: AircraftRecord?, airline: Airline?) {
        guard let directory else { return (nil, nil) }
        var airline: Airline?
        if let code = state.callsign.flatMap(SearchTerm.airlineDesignator(inCallsign:)) {
            airline = try? await directory.airlines(code: code).first
        }
        return (try await directory.record(of: state.id), airline)
    }

    // MARK: - Nearby

    /// Airborne aircraft within `radius` meters, closest first.
    public func nearby(to center: Coordinate, radius: Double = 100_000) async throws -> [NearbyAircraft] {
        let span = radius / 111_000 * 2
        let box = BoundingBox(
            center: center,
            latitudeSpan: span,
            longitudeSpan: min(360, span / max(0.1, cos(center.latitude * .pi / 180)))
        )
        let snapshot = try await provider.snapshot(in: box)
        record(snapshot.aircraft)
        return NearbyAircraft.sorted(snapshot.aircraft, from: center, within: radius)
    }

    // MARK: - Updates

    func apply(_ result: Result<AircraftSnapshot, any Error>) {
        switch result {
        case .success(let snapshot):
            record(snapshot.aircraft)
            let cutoff = snapshot.fetchedAt.addingTimeInterval(-expiry)
            aircraft = aircraft.filter { $0.value.positionTime >= cutoff || $0.key == selection }
            trails = trails.filter { aircraft[$0.key] != nil }
            lastUpdate = snapshot.fetchedAt
            recorder.record(Array(aircraft.values), at: snapshot.fetchedAt)
            if !snapshot.isComplete {
                warning = "Zoom in to see all traffic"
            } else if !snapshot.failures.isEmpty {
                warning = "Some feeds are unavailable"
            } else {
                warning = nil
            }
        case .failure(let error):
            warning = Self.describe(error)
        }
    }

    /// Eases aircraft onto fresh reports instead of letting them jump.
    @ObservationIgnored private var smoother = PositionSmoother()

    /// Where to draw an aircraft at `date`: dead-reckoned from its last report, and eased after a new one.
    public func displayCoordinate(of state: AircraftState, at date: Date) -> Coordinate {
        smoother.smoothed(state.id, state.projectedCoordinate(at: date), at: date)
    }

    private func record(_ states: [AircraftState]) {
        let now = Date.now
        for state in states {
            // A feed can lag behind what another already told us.
            let merged = aircraft[state.id]?.merged(with: state) ?? state
            if let old = aircraft[state.id], old.positionTime != merged.positionTime {
                smoother.absorb(
                    state.id, shown: displayCoordinate(of: old, at: now),
                    target: merged.projectedCoordinate(at: now), at: now)
            }
            aircraft[state.id] = merged
            trails[state.id, default: Track(icao24: state.id)].append(merged, limit: Self.trailLimit)
        }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case HTTPError.rateLimited: "Free feed limit reached. Try again later."
        case is URLError: "No connection to the flight feeds"
        default: "Flight feeds are unavailable"
        }
    }
}
