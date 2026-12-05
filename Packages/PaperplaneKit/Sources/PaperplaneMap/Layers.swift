import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// Which optional overlays are switched on.
public struct MapLayers: Hashable, Sendable {
    public var weather: Bool
    public var hazards: Bool
    public var airspace: Bool
    public var boundaries: Bool
    public var airways: Bool
    public var radar: Bool
    public var clouds: Bool
    public var lightning: Bool

    public init(
        weather: Bool = false, hazards: Bool = false, airspace: Bool = false, boundaries: Bool = false,
        airways: Bool = false, radar: Bool = false, clouds: Bool = false, lightning: Bool = false
    ) {
        self.weather = weather
        self.hazards = hazards
        self.airspace = airspace
        self.boundaries = boundaries
        self.airways = airways
        self.radar = radar
        self.clouds = clouds
        self.lightning = lightning
    }

    var isEmpty: Bool { self == MapLayers() }
}

struct LayerContent: MapContent {
    let clouds: [ImageryCell]
    let radar: [ImageryCell]
    let lightning: [ImageryCell]
    let boundaries: [ControlBoundary]
    let airways: [AirwaySegment]
    let airspace: [AirspaceArea]
    let hazards: [HazardArea]
    let stations: [StationWeather]
    let mapHeading: Double
    let units: UnitSystem
    let showDetails: () -> Void

    /// Airway names drawn on the map. All of them are in the list.
    private static let labelledAirways = 30

    /// One segment of each airway, to carry its name.
    private var labels: [AirwaySegment] {
        var seen: Set<String> = []
        return Array(airways.filter { seen.insert($0.name).inserted }.prefix(Self.labelledAirways))
    }

    var body: some MapContent {
        ForEach(clouds) { cell in
            MapPolygon(coordinates: Self.corners(cell.bounds))
                .foregroundStyle(Color(white: 0.35).opacity(cell.level > 1 ? 0.45 : 0.25))
        }
        ForEach(radar) { cell in
            MapPolygon(coordinates: Self.corners(cell.bounds))
                .foregroundStyle(Self.radarColor(cell.level).opacity(cell.level > 1 ? 0.55 : 0.35))
        }
        ForEach(lightning) { cell in
            MapPolygon(coordinates: Self.corners(cell.bounds))
                .foregroundStyle(Self.lightningColor(cell.level).opacity(0.7))
        }
        ForEach(boundaries) { boundary in
            MapPolyline(coordinates: (boundary.polygon + boundary.polygon.prefix(1)).map { CLLocationCoordinate2D($0) })
                .stroke(
                    .purple.opacity(0.8),
                    style: StrokeStyle(lineWidth: 2, dash: boundary.isFlightInformationRegion ? [8, 5] : []))
        }
        ForEach(airways) { airway in
            MapPolyline(coordinates: airway.points.map { CLLocationCoordinate2D($0) })
                .stroke(.teal.opacity(0.75), lineWidth: 1)
        }
        ForEach(labels) { airway in
            Annotation("", coordinate: CLLocationCoordinate2D(airway.points[airway.points.count / 2])) {
                badge(airway.name, color: .teal)
            }
            .annotationTitles(.hidden)
        }
        ForEach(airspace) { area in
            let color: Color = area.kind.isSpecialUse ? .red : .blue
            MapPolygon(coordinates: area.polygon.map { CLLocationCoordinate2D($0) })
                .foregroundStyle(color.opacity(0.08))
                .stroke(color.opacity(0.8), lineWidth: 1.5)
        }
        ForEach(hazards) { hazard in
            MapPolygon(coordinates: hazard.polygon.map { CLLocationCoordinate2D($0) })
                .foregroundStyle(.orange.opacity(0.18))
                .stroke(.orange, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            if let box = BoundingBox(enclosing: hazard.polygon) {
                Annotation("", coordinate: CLLocationCoordinate2D(box.center)) {
                    badge(hazard.title, color: .orange)
                }
                .annotationTitles(.hidden)
            }
        }
        ForEach(stations) { station in
            Annotation("", coordinate: CLLocationCoordinate2D(station.coordinate)) {
                // The letters say the same as the colour, for those who can't tell the colours apart.
                // The arrow points the way the wind is blowing.
                badge(
                    station.category?.rawValue ?? "?", color: station.category.color,
                    arrow: (station.windSpeed ?? 0) > 0 ? station.windDirection.map { $0 + 180 - mapHeading } : nil
                )
                .accessibilityLabel(
                    [station.name, station.category?.rawValue ?? "no category", station.conditions(units: units)]
                        .compactMap { $0 }.joined(separator: ", "))
            }
            .annotationTitles(.hidden)
        }
    }

    private static func corners(_ box: BoundingBox) -> [CLLocationCoordinate2D] {
        [(box.north, box.west), (box.north, box.east), (box.south, box.east), (box.south, box.west)]
            .map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
    }

    /// Close to the weather service's own colours, from faint to heavy.
    static func radarColor(_ level: Int) -> Color {
        switch level {
        case 1: .cyan
        case 2: .green
        case 3: .yellow
        default: .red
        }
    }

    static func lightningColor(_ level: Int) -> Color {
        switch level {
        case 1: .yellow
        case 2: .orange
        default: Color(red: 0.6, green: 0, blue: 0)
        }
    }

    private func badge(_ text: String, color: Color, arrow: Double? = nil) -> some View {
        Button(action: showDetails) {
            HStack(spacing: 2) {
                Text(text)
                if let arrow {
                    Image(systemName: "location.north.fill").rotationEffect(.degrees(arrow))
                }
            }
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Gliders, ships and space stations.
struct OtherTrafficContent: MapContent {
    let contacts: [OtherContact]
    let units: UnitSystem
    let showDetails: () -> Void

    /// Markers drawn at once. All of them are in the list.
    private static let limit = 300

    var body: some MapContent {
        ForEach(contacts.prefix(Self.limit)) { contact in
            Annotation("", coordinate: CLLocationCoordinate2D(contact.coordinate)) {
                Button(action: showDetails) {
                    Image(systemName: contact.kind.symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(contact.kind.color, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(contact.name), \(contact.measurements(units: units))")
            }
            .annotationTitles(.hidden)
        }
    }
}

extension OtherTrafficKind {
    var symbol: String {
        switch self {
        // No glider symbol exists; a paper plane is the nearest shape without an engine.
        case .gliders: "paperplane.fill"
        case .ships: "ferry.fill"
        case .satellites: "antenna.radiowaves.left.and.right"
        }
    }

    var color: Color {
        switch self {
        case .gliders: .teal
        case .ships: .indigo
        case .satellites: .pink
        }
    }

    var title: String {
        switch self {
        case .gliders: "Gliders"
        case .ships: "Ships"
        case .satellites: "Space stations"
        }
    }

    var credit: String {
        switch self {
        case .gliders: "Open Glider Network. Pilots who ask not to be tracked are left out."
        case .ships: "Fintraffic / digitraffic.fi, CC BY 4.0. Positions up to ten minutes old."
        case .satellites: "Estimated from CelesTrak orbits, so positions are approximate."
        }
    }
}

extension OtherContact {
    func measurements(units: UnitSystem) -> String {
        [
            altitude.map {
                kind == .satellites ? "\(Int($0 / 1000)) km up" : units.altitude(meters: $0)
            },
            speed.map { units.speed(metersPerSecond: $0) },
        ]
        .compactMap { $0 }.joined(separator: " · ")
    }
}

extension FlightCategory? {
    /// The colours pilots' weather maps conventionally use.
    var color: Color {
        switch self {
        case .vfr: .green
        case .mvfr: .blue
        case .ifr: .red
        case .lifr: .purple
        case nil: .gray
        }
    }
}

struct AreaInfoView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    let units: UnitSystem

    var body: some View {
        NavigationStack {
            List {
                if !model.visibleHazards.isEmpty {
                    Section("Weather hazards") {
                        ForEach(model.visibleHazards) { hazard in
                            DisclosureGroup {
                                Text(hazard.raw).font(.caption.monospaced())
                            } label: {
                                row(hazard.title, detail(hazard))
                            }
                        }
                    }
                }
                if !model.airspace.isEmpty {
                    Section("Airspace") {
                        ForEach(model.airspace.sorted { $0.name < $1.name }) { area in
                            row(area.name, "\(area.floor) to \(area.ceiling)")
                        }
                    }
                }
                if !model.boundaries.isEmpty {
                    Section("Control boundaries") {
                        ForEach(Self.unique(model.boundaries.map(boundaryName)), id: \.self) { Text($0) }
                    }
                }
                if !model.airways.isEmpty {
                    Section("Airways") {
                        Text(Self.unique(model.airways.map(\.name)).joined(separator: ", "))
                    }
                }
                if !model.radar.isEmpty || !model.clouds.isEmpty || !model.lightning.isEmpty {
                    Section("Weather pictures") {
                        if !model.radar.isEmpty {
                            Text("Radar: NOAA. Blue is faint, then green and yellow, and red is heavy.")
                        }
                        if !model.lightning.isEmpty {
                            Text(
                                "Lightning: NOAA strike density over the last quarter hour, yellow to dark red as it "
                                    + "gets denser."
                            )
                        }
                        if !model.clouds.isEmpty {
                            Text(
                                "Clouds: NOAA satellite infrared, darker where colder. Very cold ground can look like cloud."
                            )
                        }
                    }
                }
                ForEach(OtherTrafficKind.allCases, id: \.self) { kind in
                    let found = model.others.filter { $0.kind == kind }
                    if !found.isEmpty {
                        Section {
                            ForEach(found.prefix(100)) { contact in
                                Button {
                                    model.selection = nil
                                    model.move(to: contact.coordinate, latitudeSpan: kind == .satellites ? 30 : 0.3)
                                    dismiss()
                                } label: {
                                    row(contact.name, contact.measurements(units: units))
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text(kind.title)
                        } footer: {
                            Text(kind.credit)
                        }
                    }
                }
                if !model.stations.isEmpty {
                    Section("Airport weather") {
                        ForEach(model.stations) { station in
                            DisclosureGroup {
                                Text(station.raw).font(.caption.monospaced())
                            } label: {
                                row(
                                    station.name,
                                    [station.category?.rawValue ?? "No category", station.conditions(units: units)]
                                        .compactMap { $0 }.joined(separator: " · "))
                            }
                        }
                    }
                }
                Section {
                    Text("For interest only. Never use this to plan or conduct a flight.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("In This Area")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheetSizing()
    }

    private func boundaryName(_ boundary: ControlBoundary) -> String {
        // The published names are in capitals and may already end in "FIR".
        let name = boundary.name.replacing(/\ FIR$/, with: "").capitalized
        return "\(boundary.code) · \(name)" + (boundary.isFlightInformationRegion ? " (FIR)" : "")
    }

    private static func unique(_ names: [String]) -> [String] {
        Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detail(_ hazard: HazardArea) -> String {
        let heights = [hazard.floor, hazard.ceiling].compactMap { $0.map { units.altitude(meters: $0) } }
        let range = heights.isEmpty ? "" : heights.joined(separator: " to ") + " · "
        return range + "until " + hazard.validUntil.formatted(date: .omitted, time: .shortened)
    }
}
