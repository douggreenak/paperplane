import PaperplaneCore
import PaperplaneUI
import SwiftUI

public struct AirportsView: View {
    private enum Place: Hashable {
        case airport(Airport)
        case airline(AirlineProfile)
    }

    @AppStorage(SavedAirports.key) private var saved = ""
    @State private var text = ""
    @State private var results: [Airport] = []
    @State private var airlines: [AirlineProfile] = []
    @State private var selected: Place?
    private let services: AirportServices
    private let units: UnitSystem

    public init(services: AirportServices, units: UnitSystem = .aviation) {
        self.services = services
        self.units = units
    }

    public var body: some View {
        TwoColumns {
            List(selection: $selected) {
                if text.isEmpty {
                    let airports = SavedAirports(storage: saved).codes.compactMap {
                        services.airports.airport(code: $0)
                    }
                    if !airports.isEmpty {
                        Section("Saved") { rows(airports) }
                    }
                } else {
                    if !results.isEmpty {
                        Section("Airports") { rows(results) }
                    }
                    if !airlines.isEmpty {
                        Section("Airlines") {
                            ForEach(airlines) { profile in
                                LabeledContent(profile.airline.name) {
                                    Text(profile.airline.iata ?? profile.airline.icao ?? "")
                                }
                                .selectionRow(Place.airline(profile))
                            }
                        }
                    }
                }
            }
            .overlay {
                if text.isEmpty && saved.isEmpty {
                    ContentUnavailableView(
                        "Find an Airport", systemImage: "building.2",
                        description: Text("Search airports and airlines. Star an airport to keep it here."))
                } else if !text.isEmpty && results.isEmpty && airlines.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, prompt: "Airport or airline")
            .autocorrectionDisabled()
            .onChange(of: text) {
                results = services.airports.search(text)
                airlines = AirlineDatabase.bundled.search(text, limit: 5)
            }
            .navigationTitle("Airports")
        } detail: {
            NavigationStack {
                switch selected {
                case .airport(let airport):
                    AirportPage(airport: airport, services: services, units: units)
                        .id(airport)
                case .airline(let profile):
                    AirlinePage(profile: profile, provider: services.traffic, airports: services.airports) { airport in
                        NavigationLink {
                            AirportPage(airport: airport, services: services, units: units)
                        } label: {
                            AirportRow(airport: airport)
                        }
                    } extra: {
                        EmptyView()
                    }
                    .id(profile)
                case nil:
                    ContentUnavailableView("Select an Airport", systemImage: "building.2")
                        .navigationTitle("Airports")
                }
            }
        }
    }

    private func rows(_ airports: [Airport]) -> some View {
        ForEach(airports, id: \.self) { airport in
            AirportRow(airport: airport)
                .selectionRow(Place.airport(airport))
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
            AirportCode(airport.code)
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
