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

public struct LiveMapView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var model: LiveMapModel
    @State private var location: UserLocation
    @State private var camera: MapCameraPosition
    @State private var isVisible = false
    @State private var sheet: Sheet?
    @State private var cardHeight: CGFloat = 0
    @AppStorage("mapAppearance") private var appearance = MapAppearance.standard
    @AppStorage("showsNight") private var showsNight = false
    private let units: UnitSystem

    private enum Sheet: String, Identifiable {
        case search, filters, nearby
        var id: String { rawValue }
    }

    public init(model: LiveMapModel, location: UserLocation, units: UnitSystem = .aviation) {
        _model = State(initialValue: model)
        _location = State(initialValue: location)
        _camera = State(initialValue: .region(MKCoordinateRegion(model.viewport)))
        self.units = units
    }

    public var body: some View {
        // Redraw once a second to advance aircraft between polls.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            map(at: timeline.date)
                .onChange(of: timeline.date) { follow(at: timeline.date) }
        }
        .overlay(alignment: .top) {
            if let warning = model.warning {
                GlassPill(warning, systemImage: "exclamationmark.triangle")
                    .padding(.top, Spacing.small)
                    .padding(.horizontal, 64)
            }
        }
        .overlay(alignment: .topTrailing) { controls }
        .overlay(alignment: .bottom) {
            if let state = model.selected {
                AircraftDetailCard(model: model, state: state, units: units)
                    .padding(Spacing.medium)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { cardHeight = $0 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.selection)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .search: SearchView(model: model)
            case .filters: FilterView(filter: $model.filter, units: units)
            case .nearby: NearbyView(model: model, location: location, units: units)
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: model.cameraTarget) {
            guard let target = model.cameraTarget else { return }
            withAnimation { camera = .region(MKCoordinateRegion(target.region)) }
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
    }

    private var isActive: Bool { isVisible && scenePhase != .background }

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
                Menu {
                    Picker("Map style", selection: $appearance) {
                        ForEach(MapAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Day and night", isOn: $showsNight)
                } label: {
                    Label("Map options", systemImage: "square.3.layers.3d")
                        .labelStyle(.iconOnly)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(Spacing.medium)
    }

    private func control(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    private func map(at date: Date) -> some View {
        let projected = model.filtered.map { state in
            var copy = state
            copy.coordinate = state.projectedCoordinate(at: date)
            return copy
        }
        let items = Clustering.items(for: projected, in: model.viewport, selected: model.selection)
        return Map(position: $camera) {
            if showsNight {
                // The line moves slowly, so only recompute it each minute.
                let minute = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
                ForEach(Array(Solar.nightPolygons(at: minute).enumerated()), id: \.offset) { _, polygon in
                    MapPolygon(coordinates: polygon.map { CLLocationCoordinate2D($0) })
                        .foregroundStyle(.black.opacity(0.3))
                }
            }
            if let trail = model.selectedTrail, trail.points.count >= 2 {
                MapPolyline(coordinates: trail.points.map { CLLocationCoordinate2D($0.coordinate) })
                    .stroke(Palette.aircraftSelected, lineWidth: 3)
            }
            if let route = model.route, let selected = projected.first(where: { $0.id == model.selection }) {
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
                        AircraftMarker(state: state, isSelected: state.id == model.selection) {
                            model.selection = state.id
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
        .mapStyle(appearance == .satellite ? .hybrid : .standard)
        // Keeps the camera's centre, and so the selected aircraft, clear of the detail card.
        .safeAreaPadding(.bottom, model.selected == nil ? 0 : cardHeight)
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .environment(\.colorScheme, appearance == .dark ? .dark : colorScheme)
        .onMapCameraChange(frequency: .onEnd) { context in
            model.updateViewport(BoundingBox(context.region))
        }
    }

    private func follow(at date: Date) {
        guard model.isFollowing, let state = model.selected else { return }
        let target = state.projectedCoordinate(at: date)
        withAnimation(.linear(duration: 1)) {
            camera = .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(target),
                    span: MKCoordinateSpan(
                        latitudeDelta: model.viewport.latitudeSpan,
                        longitudeDelta: model.viewport.longitudeSpan
                    )
                )
            )
        }
    }

    private struct PollKey: Equatable {
        var region: BoundingBox
        var active: Bool
    }
}

private struct AircraftMarker: View {
    let state: AircraftState
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(isSelected ? Palette.aircraftSelected : Palette.aircraft)
                .shadow(color: .black.opacity(0.6), radius: 1)
                // The airplane symbol points east; track is measured from north.
                .rotationEffect(.degrees(rotates ? (state.track ?? 0) - 90 : 0))
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.callsign ?? state.id.value)
        .accessibilityIdentifier("aircraftMarker")
    }

    private var rotates: Bool { symbol == "airplane" }

    private var symbol: String {
        switch state.aircraft.category {
        case .rotorcraft: "fanblades.fill"
        case .surfaceVehicle: "car.fill"
        case .lighterThanAir: "balloon.fill"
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
