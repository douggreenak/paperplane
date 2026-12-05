import PaperplaneCore
import PaperplaneUI
import SwiftUI

struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: LiveMapModel

    @State private var text = ""
    @State private var worldwide: [AircraftState]?
    @State private var airlines: [Airline] = []
    @State private var airports: [Airport] = []
    @State private var failure: String?
    @State private var isSearching = false
    @State private var onRoute: (title: String, found: [AircraftState], unchecked: Int)?
    @AppStorage("recentSearches") private var recentStorage = ""

    private var recents: [String] { recentStorage.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            List {
                if text.isEmpty {
                    Section("Recent") {
                        if recents.isEmpty {
                            Text(
                                "Search by callsign, flight number, registration, type, airline code, airport or route."
                            )
                            .foregroundStyle(.secondary)
                        }
                        ForEach(recents, id: \.self) { recent in
                            Button(recent) {
                                text = recent
                                Task { await submit() }
                            }
                        }
                    }
                }
                aircraftSection("On the map", model.loadedMatches(for: text))
                if let worldwide {
                    aircraftSection("Worldwide", worldwide)
                }
                if !airlines.isEmpty {
                    Section("Airlines") {
                        ForEach(airlines, id: \.self) { airline in
                            Button("Show only \(airline.name)") {
                                model.filter.airline = airline.icao ?? ""
                                dismiss()
                            }
                            .disabled(airline.icao == nil)
                        }
                    }
                }
                if !airports.isEmpty {
                    Section("Airports") {
                        ForEach(airports, id: \.self) { airport in
                            Button("\(airport.code) · \(airport.name)") {
                                remember(airport.code)
                                model.selection = nil
                                model.move(to: airport.coordinate, latitudeSpan: 0.5)
                                dismiss()
                            }
                        }
                    }
                }
                if let onRoute {
                    Section {
                        ForEach(onRoute.found) { state in result(state, detail: "Airborne") }
                        if onRoute.found.isEmpty {
                            Text("None found in the air right now.").foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Flying \(onRoute.title)")
                    } footer: {
                        Text(
                            "Going by each callsign's usual route, which can be out of date."
                                + (onRoute.unchecked > 0 ? " \(onRoute.unchecked) other aircraft weren't checked." : "")
                        )
                    }
                }
                if isSearching {
                    ProgressView()
                } else if let failure {
                    Text(failure).foregroundStyle(.secondary)
                } else if worldwide?.isEmpty == true && airlines.isEmpty && airports.isEmpty {
                    Text("Nothing found. Only aircraft currently being received can be found.")
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $text, prompt: "Flight, route, registration, airport")
            .autocorrectionDisabled()
            .onSubmit(of: .search) { Task { await submit() } }
            .onChange(of: text) {
                worldwide = nil
                onRoute = nil
                airlines = []
                // Airports are on the device, so they can be suggested while typing.
                airports = AirportDatabase.bundled.search(text, limit: 5)
                failure = nil
            }
            .navigationTitle("Search")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheetSizing()
    }

    @ViewBuilder
    private func aircraftSection(_ title: LocalizedStringKey, _ states: [AircraftState]) -> some View {
        if !states.isEmpty {
            Section(title) {
                ForEach(states.prefix(30)) { state in
                    result(state, detail: state.onGround ? "Ground" : "Airborne")
                }
            }
        }
    }

    private func result(_ state: AircraftState, detail: String) -> some View {
        Button {
            remember(text)
            model.focus(on: state)
            dismiss()
        } label: {
            AircraftRow(state: state, detail: detail)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("searchResult")
    }

    /// Worldwide lookups spend the request budget, so they only run when the user submits.
    private func submit() async {
        let query = text
        guard !query.isEmpty else { return }
        remember(query)
        isSearching = true
        defer { isSearching = false }
        if let search = RouteSearch(query) {
            do {
                let results = try await model.flights(on: search)
                guard query == text else { return }
                onRoute = (search.title, results.found, results.unchecked)
                failure = nil
            } catch {
                guard query == text else { return }
                failure = LiveMapModel.describe(error)
            }
            return
        }
        async let foundAirlines = model.airlines(matching: query)
        var found: [AircraftState] = []
        var problem: String?
        do {
            found = try await model.searchWorldwide(for: query)
        } catch {
            problem = LiveMapModel.describe(error)
        }
        let results = await foundAirlines
        // The text may have changed while waiting.
        guard query == text else { return }
        airlines = results
        worldwide = found
        failure = problem
    }

    private func remember(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let updated = [query] + recents.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        recentStorage = updated.prefix(8).joined(separator: "\n")
    }
}
