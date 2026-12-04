import PaperplaneCore
import PaperplaneUI
import SwiftUI

public struct AirportsView: View {
    @AppStorage(SavedAirports.key) private var saved = ""
    @State private var text = ""
    @State private var results: [Airport] = []
    @State private var selected: Airport?
    private let services: AirportServices
    private let units: UnitSystem

    public init(services: AirportServices, units: UnitSystem = .aviation) {
        self.services = services
        self.units = units
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                if text.isEmpty {
                    let airports = SavedAirports(storage: saved).codes.compactMap {
                        services.airports.airport(code: $0)
                    }
                    if !airports.isEmpty {
                        Section("Saved") { rows(airports) }
                    }
                } else {
                    rows(results)
                }
            }
            .overlay {
                if text.isEmpty && saved.isEmpty {
                    ContentUnavailableView(
                        "Find an Airport", systemImage: "building.2",
                        description: Text("Search by city, name or code. Star an airport to keep it here."))
                } else if !text.isEmpty && results.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, prompt: "City, name or code")
            .autocorrectionDisabled()
            .onChange(of: text) { results = services.airports.search(text) }
            .navigationTitle("Airports")
            .navigationSplitViewColumnWidth(min: 300, ideal: 360)
        } detail: {
            NavigationStack {
                if let selected {
                    AirportPage(airport: selected, services: services, units: units)
                        .id(selected)
                } else {
                    ContentUnavailableView("Select an Airport", systemImage: "building.2")
                }
            }
        }
    }

    private func rows(_ airports: [Airport]) -> some View {
        ForEach(airports, id: \.self) { airport in
            NavigationLink(value: airport) { AirportRow(airport: airport) }
        }
    }
}

public struct AirportRow: View {
    private let airport: Airport

    public init(airport: Airport) {
        self.airport = airport
    }

    public var body: some View {
        HStack {
            Text(airport.code).font(.headline.monospaced()).frame(width: 48, alignment: .leading)
            VStack(alignment: .leading) {
                Text(airport.name)
                if let city = airport.city {
                    Text(city).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
