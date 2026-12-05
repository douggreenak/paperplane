import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// Terminals and gates drawn over the map.
public struct AirportLayoutView: View {
    private let airport: Airport
    private let source: any AirportLayoutSource
    private let highlight: String?

    @State private var layout: AirportLayout?
    @State private var failed = false
    @State private var selected: AirportLayout.Gate?
    @State private var camera: MapCameraPosition
    /// Gate numbers would sit on top of each other further out than this, so dots are drawn instead.
    @State private var showsNames = false
    private static let namedSpan = 0.012

    public init(airport: Airport, source: any AirportLayoutSource, highlight: String? = nil) {
        self.airport = airport
        self.source = source
        self.highlight = highlight
        _camera = State(
            initialValue: .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(
                        latitude: airport.coordinate.latitude, longitude: airport.coordinate.longitude),
                    latitudinalMeters: 3000, longitudinalMeters: 3000)))
    }

    public var body: some View {
        Map(position: $camera) {
            terminals
            gates
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            showsNames = context.region.span.latitudeDelta < Self.namedSpan
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.xSmall) {
                if let message { GlassPill(message, systemImage: "info.circle") }
                Link("© OpenStreetMap contributors", destination: URL(string: "https://openstreetmap.org/copyright")!)
                    .font(.caption2)
                    .padding(Spacing.xSmall)
                    .background(.regularMaterial, in: .capsule)
            }
            .padding(.bottom, Spacing.small)
        }
        .toolbar {
            if let gates = layout?.gates, !gates.isEmpty {
                Menu("Gates", systemImage: "list.bullet") {
                    ForEach(gates) { gate in
                        Button(gate.name) { show(gate) }
                    }
                }
            }
        }
        .navigationTitle("\(airport.code) terminals")
        .task(id: airport) { await load() }
    }

    private var terminals: some MapContent {
        ForEach(layout?.terminals ?? []) { terminal in
            MapPolygon(coordinates: terminal.outline.map(location))
                .foregroundStyle(Palette.accent.opacity(0.2))
                .stroke(Palette.accent, lineWidth: 1.5)
        }
    }

    private var gates: some MapContent {
        ForEach(layout?.gates ?? []) { gate in
            Annotation(gate.name, coordinate: location(gate.coordinate)) {
                marker(gate)
            }
            .annotationTitles(.hidden)
        }
    }

    private func marker(_ gate: AirportLayout.Gate) -> some View {
        let isSelected = selected == gate
        return Button {
            selected = gate
        } label: {
            if showsNames || isSelected {
                Text(gate.name)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(isSelected ? Palette.disrupted : Palette.accent, in: .capsule)
                    .scaleEffect(isSelected ? 1.4 : 1)
            } else {
                Circle().fill(Palette.accent).stroke(.white, lineWidth: 1).frame(width: 8, height: 8).padding(4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Gate \(gate.name)")
    }

    private var message: String? {
        if failed { return "The terminal map isn't available right now." }
        guard let layout else { return "Loading the terminal map…" }
        if layout.isEmpty { return "OpenStreetMap has no terminals or gates mapped here." }
        if let highlight {
            if let selected { return "Gate \(selected.name)" }
            return "Gate \(highlight) isn't mapped."
        }
        return selected.map { "Gate \($0.name)" }
    }

    private func load() async {
        failed = false
        do {
            let found = try await source.layout(around: airport.coordinate)
            layout = found
            if let gate = highlight.flatMap(found.gate(named:)) {
                show(gate)
            } else {
                let points = found.gates.map(\.coordinate)
                let box = BoundingBox(enclosing: points.isEmpty ? found.terminals.flatMap(\.outline) : points)
                camera = .region(region(around: box?.center ?? airport.coordinate, span: box?.latitudeSpan))
            }
        } catch {
            failed = true
            camera = .region(region(around: airport.coordinate, span: nil))
        }
    }

    private func show(_ gate: AirportLayout.Gate) {
        selected = gate
        camera = .region(
            MKCoordinateRegion(center: location(gate.coordinate), latitudinalMeters: 400, longitudinalMeters: 400))
    }

    private func region(around center: Coordinate, span: Double?) -> MKCoordinateRegion {
        let meters = min(5000, max(700, (span ?? 0.02) * 111_000 * 1.4))
        return MKCoordinateRegion(center: location(center), latitudinalMeters: meters, longitudinalMeters: meters)
    }

    private func location(_ coordinate: Coordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
