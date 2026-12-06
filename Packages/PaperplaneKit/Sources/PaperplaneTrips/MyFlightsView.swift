import PaperplaneAirports
import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

public struct MyFlightsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FollowedFlight.departure) private var records: [FollowedFlight]
    @State private var selected: UUID?
    @State private var path = NavigationPath()
    @State private var isAdding = false
    @State private var showsTrips = false
    private let services: FlightServices
    private let units: UnitSystem
    @Binding private var newFlight: String?
    @State private var prefill = ""

    /// Setting `newFlight` opens the add form with that flight number.
    public init(services: FlightServices, units: UnitSystem = .aviation, newFlight: Binding<String?> = .constant(nil)) {
        _newFlight = newFlight
        self.services = services
        self.units = units
    }

    /// On the Mac ⌘N opens a new window, and the Go menu has Add Flight on ⇧⌘N.
    private static var addShortcut: KeyboardShortcut? {
        #if os(macOS)
            nil
        #else
            KeyboardShortcut("n")
        #endif
    }

    public var body: some View {
        // Two columns where there's room; a single stack on a phone.
        TwoColumns {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                list(at: timeline.date)
            }
            .navigationTitle("My Flights")
            .modifier(ImportExportMenu(services: services))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Flight", systemImage: "plus") { isAdding = true }
                        .keyboardShortcut(Self.addShortcut)
                }
                ToolbarItem {
                    Button("Trips", systemImage: "suitcase") { showsTrips = true }
                }
            }
            .sheet(isPresented: $isAdding) {
                FlightEditor(services: services, number: prefill)
            }
            .onChange(of: newFlight, initial: true) {
                guard let number = newFlight else { return }
                prefill = number
                isAdding = true
                newFlight = nil
            }
            .onChange(of: isAdding) {
                if !isAdding { prefill = "" }
            }
            .sheet(isPresented: $showsTrips) {
                TripsView()
            }
        } detail: {
            NavigationStack(path: $path) {
                Group {
                    if let selected {
                        FlightDetailView(id: selected, services: services, units: units)
                            .id(selected)
                    } else {
                        ContentUnavailableView("Select a Flight", systemImage: "airplane")
                            .navigationTitle("My Flights")
                    }
                }
                .navigationDestination(for: Airport.self) { airport in
                    AirportPage(airport: airport, services: services.airportPages, units: units)
                }
            }
        }
        .onChange(of: selected) { path = NavigationPath() }
        // A deleted flight leaves nothing to show.
        .onChange(of: records.map(\.flightID)) {
            if let id = selected, !records.contains(where: { $0.flightID == id }) { selected = nil }
        }
    }

    @ViewBuilder
    private func list(at now: Date) -> some View {
        let sections = FlightSections(records, now: now)
        if records.isEmpty {
            ContentUnavailableView {
                Label("No Flights Yet", systemImage: "airplane.departure")
            } description: {
                Text("Add a flight to follow it.")
            } actions: {
                Button("Add Flight") { isAdding = true }
                    .buttonStyle(.glassProminent)
            }
        } else {
            List(selection: $selected) {
                section("Upcoming", sections.upcoming, now: now)
                section("Past", sections.past, now: now)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [FlightItem], now: Date) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    FlightRow(item: item, now: now)
                        .selectionRow(item.id)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(item.id) }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(item.id) }
                        }
                }
            }
        }
    }

    private func delete(_ id: UUID) {
        try? FlightStore(context: context).unfollow(id: id)
    }
}

struct FlightRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: FlightItem
    let now: Date

    var body: some View {
        let flight = item.flight
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            // At the largest sizes a badge beside the route leaves neither room for a word.
            let header =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xSmall))
                : AnyLayout(HStackLayout())
            header {
                Text("\(flight.origin.airport.code) → \(flight.destination.airport.code)")
                    .font(.headline)
                if !typeSize.isAccessibilitySize { Spacer() }
                StatusBadge(flight.expectedStatus(at: now))
            }
            if let departure = flight.departureTime {
                Text(
                    "\(flight.number) · \(FlightFormat.day(departure, at: flight.origin.airport)) · "
                        + FlightFormat.time(departure, at: flight.origin.airport)
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if departure > now && flight.status != .cancelled {
                    Text("Departs \(departure, format: .relative(presentation: .named))")
                        .font(.caption)
                }
            }
            if let trip = item.record.trip {
                Label(trip.name, systemImage: "suitcase").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
