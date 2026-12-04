import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// Which optional overlays are switched on.
public struct MapLayers: Hashable, Sendable {
    public var weather: Bool
    public var hazards: Bool
    public var airspace: Bool

    public init(weather: Bool = false, hazards: Bool = false, airspace: Bool = false) {
        self.weather = weather
        self.hazards = hazards
        self.airspace = airspace
    }

    var isEmpty: Bool { !weather && !hazards && !airspace }
}

struct LayerContent: MapContent {
    let airspace: [AirspaceArea]
    let hazards: [HazardArea]
    let stations: [StationWeather]
    let mapHeading: Double
    let units: UnitSystem
    let showDetails: () -> Void

    var body: some MapContent {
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
