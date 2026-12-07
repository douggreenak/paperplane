import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

public enum MapAppearance: String, CaseIterable, Sendable {
    case standard
    case satellite
    case dark

    var title: LocalizedStringKey {
        switch self {
        case .standard: "Standard"
        case .satellite: "Satellite"
        case .dark: "Dark"
        }
    }
}

/// Where the camera sits while following an aircraft in 3D.
public enum FollowView: String, CaseIterable, Sendable {
    case overhead
    case chase
    case cockpit

    var title: LocalizedStringKey {
        switch self {
        case .overhead: "Overhead"
        case .chase: "Chase"
        case .cockpit: "Cockpit"
        }
    }
}

public struct LiveMapView: View {
    /// The app declares a window with this identifier that shows only the map.
    public static let windowID = "map"
    /// The identifier of the app's full window.
    public static let mainWindowID = "main"
    private let isOwnWindow: Bool

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.serverClient) private var server
    @Environment(\.colorScheme) private var colorScheme
    @State private var model: LiveMapModel
    @State private var location: UserLocation
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @Environment(\.openWindow) private var openWindow
    @State private var camera: MapCameraPosition
    @State private var isVisible = false
    @State private var sheet: Sheet?
    /// The aircraft and view the camera has already jumped to.
    @State private var arrived: String?
    /// Degrees the map is rotated. Markers are drawn in screen space, so they have to allow for it.
    @State private var mapHeading = 0.0
    @AppStorage("mapAppearance") private var appearance = MapAppearance.standard
    @AppStorage("showsNight") private var showsNight = false
    @AppStorage("shows3D") private var shows3D = false
    @AppStorage("followView") private var followView = FollowView.overhead
    @AppStorage("watchlist") private var watchlist = "[]"
    @AppStorage("layerWeather") private var showsWeather = false
    @AppStorage("notifiesEmergencies") private var notifiesEmergencies = false
    @AppStorage("layerHazards") private var showsHazards = false
    @AppStorage("layerAirspace") private var showsAirspace = false
    @AppStorage("layerBoundaries") private var showsBoundaries = false
    @AppStorage("layerAirways") private var showsAirways = false
    @AppStorage("layerRadar") private var showsRadar = false
    @AppStorage("layerClouds") private var showsClouds = false
    @AppStorage("layerLightning") private var showsLightning = false
    @AppStorage("layerGliders") private var showsGliders = false
    @AppStorage("layerShips") private var showsShips = false
    @AppStorage("layerSatellites") private var showsSatellites = false
    private let units: UnitSystem

    private enum Sheet: String, Identifiable {
        case search, filters, nearby, watchlist, emergencies, area, history
        var id: String { rawValue }
    }

    public init(model: LiveMapModel, location: UserLocation, units: UnitSystem = .aviation, isOwnWindow: Bool = false) {
        self.isOwnWindow = isOwnWindow
        _model = State(initialValue: model)
        _location = State(initialValue: location)
        _camera = State(initialValue: .region(MKCoordinateRegion(model.viewport)))
        self.units = units
    }

    public var body: some View {
        // Redraw regularly to advance aircraft between polls.
        TimelineView(.periodic(from: .now, by: model.redrawInterval)) { timeline in
            map(at: timeline.date)
                .onChange(of: timeline.date) { follow(at: timeline.date) }
        }
        .overlay(alignment: .top) {
            VStack(spacing: Spacing.small) {
                if !model.emergencies.isEmpty {
                    Button {
                        sheet = .emergencies
                    } label: {
                        GlassPill(
                            "\(model.emergencies.count) squawking emergency",
                            systemImage: "exclamationmark.octagon.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.disrupted)
                }
                if let warning = model.warning ?? (layers.isEmpty ? nil : model.layerWarning)
                    ?? (otherKinds.isEmpty ? nil : model.otherWarning)
                {
                    GlassPill(warning, systemImage: "exclamationmark.triangle")
                }
            }
            .padding(.top, Spacing.small)
            .padding(.horizontal, 64)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        // Capped like the system's own bars, or the buttons cover the map. A long press shows them large.
        .overlay(alignment: .topTrailing) { controls.dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
        .overlay(alignment: .bottom) {
            if model.replayTime != nil, let span = model.recorder.span {
                ReplayBar(span: span, time: Binding(get: { model.replayTime }, set: { model.replayTime = $0 }))
                    .padding(Spacing.medium)
            } else if let state = model.selected {
                AircraftDetailCard(model: model, state: state, units: units)
                    .padding(Spacing.medium)
                    .transition(reducesMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Only the card animates. Animating the map itself made it blank while it caught up.
        .animation(.snappy, value: model.selection == nil)
        .sheet(item: $sheet) { sheetContent($0) }
        #if os(macOS)
            .navigationTitle("Map")
        #endif
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: model.cameraTarget) {
            guard let target = model.cameraTarget else { return }
            withAnimation(reducesMotion ? nil : .default) { camera = .region(MKCoordinateRegion(target.region)) }
        }
        // Panning by hand ends follow mode.
        .onChange(of: camera.positionedByUser) {
            if camera.positionedByUser { model.isFollowing = false }
        }
        .task(id: PollKey(region: model.region, active: isActive)) {
            guard isActive else { return }
            await model.run()
        }
        .task(id: model.selection) { await model.loadDetails() }
        .onChange(of: model.emergencies.map(\.id)) {
            let fresh = model.newEmergencies()
            guard notifiesEmergencies else { return }
            Task { for state in fresh { await EmergencyNotifier.announce(state) } }
        }
        .task(id: LayerKey(region: model.region, layers: layers, active: isActive)) {
            guard isActive else { return }
            // Let the map settle, then keep the layers fresh.
            var delay = Duration.milliseconds(700)
            while (try? await Task.sleep(for: delay)) != nil {
                await model.loadLayers(layers)
                guard !layers.isEmpty else { return }
                // Radar pictures change every few minutes.
                delay = .seconds(layers.radar || layers.lightning ? 300 : 600)
            }
        }
        .task(id: OtherKey(region: model.region, kinds: otherKinds, active: isActive)) {
            guard isActive else { return }
            var delay = Duration.milliseconds(700)
            while (try? await Task.sleep(for: delay)) != nil {
                await model.loadOtherTraffic(otherKinds)
                guard !otherKinds.isEmpty else { return }
                // These move, so they are refreshed far more often than the layers.
                delay = .seconds(10)
            }
        }
        .onChange(of: shows3D) { tilt() }
        .task { if shows3D { tilt() } }
    }

    private var isActive: Bool { isVisible && scenePhase != .background }

    private var layers: MapLayers {
        MapLayers(
            weather: showsWeather, hazards: showsHazards, airspace: showsAirspace, boundaries: showsBoundaries,
            airways: showsAirways, radar: showsRadar, clouds: showsClouds,
            lightning: showsLightning)
    }

    private var otherKinds: Set<OtherTrafficKind> {
        var kinds: Set<OtherTrafficKind> = []
        if showsGliders { kinds.insert(.gliders) }
        if showsShips { kinds.insert(.ships) }
        if showsSatellites { kinds.insert(.satellites) }
        return kinds
    }

    private var controls: some View {
        GlassEffectContainer(spacing: Spacing.small) {
            VStack(spacing: Spacing.small) {
                control("Search", "magnifyingglass") { sheet = .search }
                    .keyboardShortcut("f")
                control(
                    "Filters",
                    model.filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
                ) { sheet = .filters }
                control("Nearby", "location") { sheet = .nearby }
                control("Watchlist", "star") { sheet = .watchlist }
                Menu {
                    Picker("Map style", selection: $appearance) {
                        ForEach(MapAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Day and night", isOn: $showsNight)
                    Toggle("3D terrain", isOn: $shows3D)
                    if shows3D {
                        Picker("Following view", selection: $followView) {
                            ForEach(FollowView.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    Section("Weather") {
                        Toggle("Radar (US)", isOn: $showsRadar)
                        Toggle("Clouds", isOn: $showsClouds)
                        Toggle("Lightning", isOn: $showsLightning)
                        Toggle("Airport weather", isOn: $showsWeather)
                        Toggle("Weather hazards", isOn: $showsHazards)
                    }
                    Section("Airspace and ATC (US)") {
                        Toggle("Airspace", isOn: $showsAirspace)
                        Toggle("Control boundaries", isOn: $showsBoundaries)
                        Toggle("Airways", isOn: $showsAirways)
                    }
                    Section("Other traffic") {
                        Toggle("Gliders (FLARM)", isOn: $showsGliders)
                        Toggle("Ships (Baltic)", isOn: $showsShips)
                        Toggle("Space stations", isOn: $showsSatellites)
                    }
                    Section {
                        if !layers.isEmpty || !otherKinds.isEmpty {
                            Button("In this area", systemImage: "list.bullet") { sheet = .area }
                        }
                    }
                    if isOwnWindow {
                        // The system may bring back only this window, so there has to be a way to the rest.
                        Button("Open all of Paperplane", systemImage: "macwindow") {
                            openWindow(id: Self.mainWindowID)
                        }
                    } else if supportsWindows {
                        // A window of its own can be moved to a second screen and filled.
                        Button("Open map in new window", systemImage: "macwindow.badge.plus") {
                            openWindow(id: Self.windowID)
                        }
                    }
                    Button("Emergencies", systemImage: "exclamationmark.octagon") { sheet = .emergencies }
                    Button("Replay", systemImage: "clock.arrow.circlepath") { model.startReplay() }
                        .disabled(model.recorder.span == nil)
                    if server != nil {
                        Button("Past traffic from my server", systemImage: "externaldrive.badge.timemachine") {
                            sheet = .history
                        }
                    }
                } label: {
                    Label("Map options", systemImage: "square.3.layers.3d")
                        .labelStyle(.iconOnly)
                        .frame(width: 24, height: 24)
                }
                #if os(macOS)
                    // Mac menus ignore the glass button style, so the surface is drawn around them.
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .padding(6)
                    .glassSurface(in: .circle, interactive: true)
                #else
                    .menuStyle(.button)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .menuIndicator(.hidden)
                    .fixedSize()
                #endif
            }
        }
        .padding(Spacing.medium)
        // Leaves room for the compass, which appears when the map is rotated.
        .padding(.top, abs(mapHeading) > 0.5 ? 52 : 0)
    }

    private func control(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: symbol)
        }
    }

    private func map(at date: Date) -> some View {
        // Replayed positions are already advanced to the replay time.
        let projected =
            model.replayTime != nil
            ? model.filtered
            : model.filtered.map { state in
                var copy = state
                copy.coordinate = model.displayCoordinate(of: state, at: date)
                return copy
            }
        let showsBadges = model.viewport.latitudeSpan < 4
        let items = Clustering.items(for: projected, in: model.viewport, selected: model.selection)
        let watched = Set(Watchlist(json: watchlist).items.map(\.icao24))
        return Map(position: $camera) {
            if showsNight {
                // The line moves slowly, so only recompute it each minute.
                let minute = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
                ForEach(Array(Solar.nightPolygons(at: minute).enumerated()), id: \.offset) { _, polygon in
                    MapPolygon(coordinates: polygon.map { CLLocationCoordinate2D($0) })
                        .foregroundStyle(.black.opacity(0.3))
                }
            }
            LayerContent(
                clouds: showsClouds ? model.clouds : [], radar: showsRadar ? model.radar : [],
                lightning: showsLightning ? model.lightning : [],
                boundaries: showsBoundaries ? model.boundaries : [], airways: showsAirways ? model.airways : [],
                airspace: showsAirspace ? model.airspace : [],
                hazards: showsHazards ? model.visibleHazards : [],
                stations: showsWeather ? model.stations : [], mapHeading: mapHeading, units: units
            ) { sheet = .area }
            OtherTrafficContent(
                contacts: model.others.filter { otherKinds.contains($0.kind) }, units: units
            ) { sheet = .area }
            if let trail = model.selectedTrail, trail.points.count >= 2 {
                MapPolyline(coordinates: trail.points.map { CLLocationCoordinate2D($0.coordinate) })
                    .stroke(Palette.aircraftSelected, lineWidth: 3)
            }
            if let route = model.route, let selected = projected.first(where: { $0.id == model.selection }) {
                // Where it came from: from the departure airport to where the recorded path begins.
                let began = model.selectedTrail?.points.first?.coordinate ?? selected.coordinate
                if route.origin.coordinate.distance(to: began) > 30_000 {
                    MapPolyline(
                        coordinates: [
                            CLLocationCoordinate2D(route.origin.coordinate), CLLocationCoordinate2D(began),
                        ],
                        contourStyle: .geodesic
                    )
                    .stroke(Palette.aircraftSelected.opacity(0.55), lineWidth: 2)
                }
                Marker(
                    route.origin.iata ?? route.origin.name,
                    systemImage: "airplane.departure",
                    coordinate: CLLocationCoordinate2D(route.origin.coordinate)
                )
                // Estimated path still to fly.
                MapPolyline(
                    coordinates: [
                        CLLocationCoordinate2D(selected.coordinate),
                        CLLocationCoordinate2D(route.destination.coordinate),
                    ],
                    contourStyle: .geodesic
                )
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                Marker(
                    route.destination.iata ?? route.destination.name,
                    systemImage: "airplane.arrival",
                    coordinate: CLLocationCoordinate2D(route.destination.coordinate)
                )
            }
            ForEach(items) { item in
                switch item {
                case .aircraft(let state):
                    Annotation(state.callsign ?? "", coordinate: CLLocationCoordinate2D(state.coordinate)) {
                        AircraftMarker(
                            state: state, isSelected: state.id == model.selection,
                            isWatched: watched.contains(state.id),
                            showsBadge: showsBadges,
                            mapHeading: mapHeading,
                            units: units
                        ) {
                            // Details are about now, so they stay closed during a replay.
                            if model.replayTime == nil { model.selection = state.id }
                        }
                    }
                    .annotationTitles(.hidden)
                case .cluster(_, let coordinate, let count):
                    Annotation("", coordinate: CLLocationCoordinate2D(coordinate)) {
                        ClusterMarker(count: count) {
                            model.move(to: coordinate, latitudeSpan: model.viewport.latitudeSpan / 4)
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(style)
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .environment(\.colorScheme, appearance == .dark ? .dark : colorScheme)
        .onMapCameraChange(frequency: .onEnd) { context in
            mapHeading = context.camera.heading
            model.updateViewport(BoundingBox(context.region))
        }
    }

    @ViewBuilder
    private func sheetContent(_ which: Sheet) -> some View {
        @Bindable var model = model
        switch which {
        case .search: SearchView(model: model)
        case .filters:
            FilterView(filter: $model.filter, units: units) { model.move(to: $0.coordinate, latitudeSpan: 1) }
        case .nearby: NearbyView(model: model, location: location, units: units)
        case .watchlist: WatchlistView(model: model)
        case .emergencies: EmergencyView(model: model)
        case .area: AreaInfoView(model: model, units: units)
        case .history:
            NavigationStack {
                TrafficPlaybackView(region: model.viewport)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } }
                    }
            }
            #if os(macOS)
                .frame(minWidth: 640, minHeight: 480)
            #endif
        }
    }

    private var style: MapStyle {
        let elevation: MapStyle.Elevation = shows3D ? .realistic : .automatic
        return appearance == .satellite ? .hybrid(elevation: elevation) : .standard(elevation: elevation)
    }

    /// Switches the camera between a flat view and a tilted one over the same spot.
    private func tilt() {
        let center = CLLocationCoordinate2D(model.viewport.center)
        withAnimation(reducesMotion ? nil : .default) {
            if shows3D {
                let height = model.viewport.latitudeSpan * 111_000
                camera = .camera(
                    MapCamera(centerCoordinate: center, distance: max(5000, height * 0.9), heading: 0, pitch: 60))
            } else {
                camera = .region(MKCoordinateRegion(model.viewport))
            }
        }
    }

    private func follow(at date: Date) {
        guard model.isFollowing, let state = model.selected else {
            arrived = nil
            return
        }
        let position = state.projectedCoordinate(at: date)
        let next: MapCameraPosition
        if shows3D && followView != .overhead {
            let heading = state.track ?? 0
            // The cockpit view looks ahead of the aircraft from close in. MapKit cameras can't sit at altitude.
            let cockpit = followView == .cockpit
            next = .camera(
                MapCamera(
                    centerCoordinate: CLLocationCoordinate2D(
                        cockpit ? position.moved(by: 4000, bearing: heading) : position),
                    distance: cockpit ? 3000 : 12_000, heading: heading, pitch: cockpit ? 80 : 65))
        } else {
            next = .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(position),
                    span: MKCoordinateSpan(
                        latitudeDelta: model.viewport.latitudeSpan, longitudeDelta: model.viewport.longitudeSpan)))
        }
        // Jump there first: an animation from far away is restarted by the next tick and never arrives.
        let pose = "\(state.id.value) \(shows3D) \(followView.rawValue)"
        if arrived == pose && !reducesMotion {
            withAnimation(.linear(duration: 0.8)) { camera = next }
        } else {
            camera = next
            arrived = pose
        }
    }

    private struct LayerKey: Equatable {
        var region: BoundingBox
        var layers: MapLayers
        var active: Bool
    }

    private struct OtherKey: Equatable {
        var region: BoundingBox
        var kinds: Set<OtherTrafficKind>
        var active: Bool
    }

    private struct PollKey: Equatable {
        var region: BoundingBox
        var active: Bool
    }
}

private struct AircraftMarker: View {
    let state: AircraftState
    let isSelected: Bool
    let isWatched: Bool
    let showsBadge: Bool
    let mapHeading: Double
    let units: UnitSystem
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(tint)
                .shadow(color: .black.opacity(0.6), radius: 1)
                .rotationEffect(.degrees(heading.map { (state.track ?? 0) - $0 - mapHeading } ?? 0))
                .frame(width: 44, height: 44)
                .background {
                    // Rings and the star say what the colours say, for those who can't tell the colours apart.
                    if state.emergency != nil {
                        Circle().stroke(Palette.disrupted, lineWidth: 3).padding(6)
                    } else if isSelected {
                        Circle().stroke(.white, lineWidth: 2).shadow(color: .black.opacity(0.6), radius: 1).padding(6)
                    }
                }
                .overlay(alignment: .top) {
                    if showsBadge, let code = AirlineBadge.code(from: state.callsign) {
                        AirlineBadge(code: code).offset(y: -4)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isWatched {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.watched)
                            .shadow(color: .white, radius: 1)
                            .padding(6)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        #if os(iOS)
            .hoverEffect(.highlight)
        #endif
        .accessibilityLabel(state.callsign ?? state.id.value)
        .accessibilityValue(spokenValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("aircraftMarker")
    }

    /// What a sighted person reads from the icon, plus how high it is.
    private var spokenValue: String {
        var parts: [String] = []
        if let emergency = state.emergency { parts.append(emergency.title) }
        if isWatched { parts.append("Watched") }
        if state.onGround {
            parts.append("On the ground")
        } else if let altitude = state.altitude {
            parts.append("\(units.altitude(meters: altitude)) altitude")
        }
        return parts.joined(separator: ", ")
    }

    private var tint: Color {
        if isSelected || state.emergency != nil { return Palette.aircraftSelected }
        return isWatched ? Palette.watched : Palette.aircraft
    }

    /// Where the symbol points when unrotated, in degrees from north. Nil for symbols that stay upright.
    private var heading: Double? {
        switch symbol {
        case "airplane": 90
        case "paperplane.fill": 45
        default: nil
        }
    }

    private var symbol: String {
        switch state.aircraft.category {
        case .rotorcraft: "fanblades.fill"
        case .surfaceVehicle: "car.fill"
        case .lighterThanAir: "balloon.fill"
        case .unmanned: "drone.fill"
        // No glider symbol exists; a paper plane is the nearest shape without an engine.
        case .glider: "paperplane.fill"
        default: "airplane"
        }
    }

    private var size: CGFloat {
        switch state.aircraft.category {
        case .heavy: 22
        case .light, .glider, .surfaceVehicle, .unmanned: 13
        default: 17
        }
    }
}

private struct ClusterMarker: View {
    let count: Int
    let zoom: () -> Void

    var body: some View {
        Button(action: zoom) {
            Text(count, format: .number)
                .font(Typography.label)
                .foregroundStyle(.black)
                .padding(Spacing.small)
                .frame(minWidth: 32, minHeight: 32)
                .background(Palette.aircraft, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) aircraft")
    }
}

extension CLLocationCoordinate2D {
    init(_ c: Coordinate) {
        self.init(latitude: c.latitude, longitude: c.longitude)
    }
}

extension BoundingBox {
    init(_ region: MKCoordinateRegion) {
        self.init(
            center: Coordinate(latitude: region.center.latitude, longitude: region.center.longitude),
            latitudeSpan: region.span.latitudeDelta,
            longitudeSpan: region.span.longitudeDelta
        )
    }
}

extension MKCoordinateRegion {
    init(_ box: BoundingBox) {
        self.init(
            center: CLLocationCoordinate2D(box.center),
            span: MKCoordinateSpan(latitudeDelta: box.latitudeSpan, longitudeDelta: box.longitudeSpan)
        )
    }
}
