import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// Registry and airline details for one aircraft.
struct AircraftAboutView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    /// The aircraft as it was when the sheet opened.
    @State private var state: AircraftState
    @State private var record: AircraftRecord?
    @State private var airline: Airline?
    @State private var isLoading = true
    @State private var failed = false
    @AppStorage("watchlist") private var watchlist = "[]"
    @State private var group = ""

    let units: UnitSystem

    init(model: LiveMapModel, state: AircraftState, units: UnitSystem = .aviation) {
        self.model = model
        self.units = units
        _state = State(initialValue: state)
    }

    /// The flight itself: where it is going and how it is flying now.
    @ViewBuilder
    private var flightSection: some View {
        Section("This flight") {
            if let route = model.route {
                row(
                    "From",
                    "\(route.origin.iata ?? route.origin.icao ?? "") · \(route.origin.city ?? route.origin.name)")
                row(
                    "To",
                    "\(route.destination.iata ?? route.destination.icao ?? "") · \(route.destination.city ?? route.destination.name)"
                )
                row("Flight number", route.flightNumber)
                if let position = model.selected?.coordinate {
                    let fit = route.fit(of: position)
                    let flown = max(0, min(fit.along, fit.total))
                    FlightProgressBar(
                        origin: route.origin.iata ?? route.origin.icao ?? "",
                        destination: route.destination.iata ?? route.destination.icao ?? "",
                        fraction: fit.total > 0 ? flown / fit.total : 0,
                        flown: units.distance(meters: flown), remaining: units.distance(meters: fit.total - flown))
                }
            } else {
                Text("No route is known for this flight.").foregroundStyle(.secondary)
            }
            row("Altitude", state.onGround ? "Ground" : state.altitude.map { units.altitude(meters: $0) })
            row("Speed", state.groundSpeed.map { units.speed(metersPerSecond: $0) })
            row("Vertical rate", state.verticalRate.map { units.verticalRate(metersPerSecond: $0) })
            row("Squawk", state.squawk)
            if let trail = model.selectedTrail, trail.points.count >= 2 {
                TrailGraph(trail: trail, units: units)
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                flightSection
                if let tail = record?.registration ?? state.aircraft.registration {
                    AircraftPhotoSection(registration: tail).id(tail)
                }
                Section("Aircraft") {
                    row("Registration", record?.registration ?? state.aircraft.registration)
                    row("Manufacturer", record?.manufacturer)
                    row("Model", record?.model)
                    row("Type code", record?.typeCode ?? state.aircraft.typeCode)
                    row("Registered owner", record?.owner)
                    row("Country", record?.country ?? state.originCountry)
                    row("ICAO 24", state.id.value.uppercased())
                    if isLoading {
                        ProgressView()
                    } else if failed {
                        Text("The aircraft registry isn't available.").foregroundStyle(.secondary)
                    } else if record == nil {
                        Text("This aircraft isn't in the registry.").foregroundStyle(.secondary)
                    }
                }
                if let tail = record?.registration ?? state.aircraft.registration {
                    RegistrySection(registration: tail).id(tail)
                }
                watchSection
                if let airline {
                    // The airline is inferred from the callsign.
                    Section("Airline") {
                        row("Name", airline.name)
                        row("ICAO", airline.icao)
                        row("IATA", airline.iata)
                        row("Radio callsign", airline.radioCallsign)
                        row("Country", airline.country)
                        if let profile = AirlineDatabase.bundled.profile(for: airline) {
                            NavigationLink("Airline page") { airlinePage(profile) }
                        }
                        if let code = airline.icao {
                            Button("Show only this airline") {
                                model.filter.airline = code
                                dismiss()
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(state.callsign ?? state.id.value.uppercased())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                group = Watchlist(json: watchlist).items.first { $0.icao24 == state.id }?.group ?? ""
                await load()
            }
        }
        .sheetSizing()
    }

    private func airlinePage(_ profile: AirlineProfile) -> some View {
        AirlinePage(
            profile: profile, provider: model.traffic,
            onSelect: { state in
                model.focus(on: state)
                dismiss()
            }
        ) { airport in
            Button("\(airport.code) · \(airport.name)") {
                model.selection = nil
                model.move(to: airport.coordinate, latitudeSpan: 0.5)
                dismiss()
            }
        } extra: {
            EmptyView()
        }
    }

    private var watchSection: some View {
        Section("Watchlist") {
            let list = Watchlist(json: watchlist)
            TextField("Group or fleet (optional)", text: $group)
            if list.contains(state.id) {
                Button("Save group") { save(list) }
                Button("Stop watching", role: .destructive) {
                    var list = list
                    list.remove(state.id)
                    watchlist = list.json
                }
            } else {
                Button("Watch this aircraft", systemImage: "star") { save(list) }
            }
        }
    }

    private func save(_ list: Watchlist) {
        var list = list
        let registration = record?.registration ?? state.aircraft.registration
        list.add(
            WatchedAircraft(
                icao24: state.id, registration: registration,
                label: registration ?? state.callsign ?? state.id.value.uppercased(),
                group: group.trimmingCharacters(in: .whitespaces)))
        watchlist = list.json
    }

    @ViewBuilder
    private func row(_ label: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(label, value: value)
        }
    }

    private func load() async {
        do {
            (record, airline) = try await model.about(state)
        } catch {
            failed = true
        }
        isLoading = false
    }
}
