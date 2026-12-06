import PaperplaneAirports
import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

struct FlightDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var textSize
    @Query private var records: [FollowedFlight]
    private let id: UUID
    private let services: FlightServices
    private let units: UnitSystem
    @State private var isEditing = false
    @State private var confirmsDelete = false

    init(id: UUID, services: FlightServices, units: UnitSystem) {
        self.id = id
        self.services = services
        self.units = units
        _records = Query(filter: #Predicate<FollowedFlight> { $0.flightID == id })
    }

    var body: some View {
        if let item = records.first.flatMap(FlightItem.init) {
            content(item)
        } else {
            ContentUnavailableView("Flight Not Found", systemImage: "airplane")
        }
    }

    private func content(_ item: FlightItem) -> some View {
        let flight = item.flight
        return TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            Form {
                Section {
                    header(flight, now: now)
                }
                if flight.isLiveTrackable(at: now) {
                    LiveFlightSection(flight: flight, tracker: services.tracker, units: units)
                } else if flight.isInboundTrackable(at: now) {
                    InboundSection(flight: flight, tracker: services.tracker, units: units)
                }
                ConnectionSection(flightID: id)
                FlightOnTimeSection(flight: flight)
                ServerFlightSection(flight: flight).id(flight.id)
                timelineSection(flight, now: now)
                detailsSection(flight)
                bookingSection(flight)
                Section("Airports") {
                    ForEach([flight.origin.airport, flight.destination.airport], id: \.self) { airport in
                        NavigationLink(value: airport) { AirportRow(airport: airport) }
                    }
                }
                if let profile = airline(of: flight) {
                    Section("Airline") {
                        NavigationLink(profile.airline.name) {
                            FlightAirlinePage(profile: profile, services: services, units: units)
                        }
                    }
                }
                GlanceSection(flight: flight, now: now)
                Section("Notes") {
                    NotesEditor(id: id, notes: item.record.notes)
                }
                Section {
                    Button("Delete Flight", role: .destructive) { confirmsDelete = true }
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle(flight.number)
        .toolbar {
            ShareLink(item: flight.shareText) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button("Edit") { isEditing = true }
        }
        .sheet(isPresented: $isEditing) {
            FlightEditor(services: services, flight: flight, tripID: item.record.trip?.id)
        }
        .confirmationDialog("Delete this flight?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                try? FlightStore(context: context).unfollow(id: id)
            }
        }
    }

    /// The flight's airline in the bundled table, going by what's recorded or by the flight number.
    private func airline(of flight: Flight) -> AirlineProfile? {
        if let airline = flight.airline { return AirlineDatabase.bundled.profile(for: airline) }
        return SearchTerm(flight.number).iataFlight.flatMap { AirlineDatabase.bundled.profile(code: $0.airline) }
    }

    private func header(_ flight: Flight, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack {
                Text(flight.airline?.name ?? "Flight").foregroundStyle(.secondary)
                Spacer()
                StatusBadge(flight.expectedStatus(at: now))
            }
            // Side by side there isn't room for large text, so the ends stack instead.
            let stacked = textSize.isAccessibilitySize
            let layout =
                stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.medium))
                : AnyLayout(HStackLayout(alignment: .top))
            layout {
                endpoint(flight.origin, time: flight.departureTime, alignment: .leading)
                if !stacked { Spacer() }
                VStack(alignment: stacked ? .leading : .center) {
                    Image(systemName: stacked ? "arrow.down" : "airplane").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if let duration = flight.duration {
                        Text(FlightFormat.duration(duration)).font(.caption)
                    }
                    Text(FlightFormat.distance(flight.distance, units: units))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !stacked { Spacer() }
                endpoint(flight.destination, time: flight.arrivalTime, alignment: stacked ? .leading : .trailing)
            }
            Text("Status is estimated from the times you entered.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func endpoint(_ end: FlightEndpoint, time: Date?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment) {
            Text(end.airport.code).font(.largeTitle.bold())
            if let time {
                Text(FlightFormat.time(time, at: end.airport)).font(Typography.value)
                Text(FlightFormat.day(time, at: end.airport)).font(.caption).foregroundStyle(.secondary)
                if let planned = end.times.scheduled, abs(time.timeIntervalSince(planned)) >= 60 {
                    let late = time > planned
                    Text(
                        "\(FlightFormat.duration(abs(time.timeIntervalSince(planned)))) \(late ? "late" : "early") · "
                            + "was \(FlightFormat.time(planned, at: end.airport))"
                    )
                    .font(.caption2)
                    .foregroundStyle(late ? Palette.delayed : Palette.onTime)
                }
            }
        }
    }

    private func timelineSection(_ flight: Flight, now: Date) -> some View {
        Section("Timeline") {
            ForEach(flight.timeline(at: now)) { event in
                HStack {
                    Image(systemName: event.isPast ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(event.isPast ? Palette.onTime : Palette.neutral)
                        .accessibilityLabel(event.isPast ? "Done" : "Upcoming")
                    VStack(alignment: .leading) {
                        Text(title(event.kind))
                        Text(event.airport.name).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(FlightFormat.time(event.time, at: event.airport))
                        Text(event.time, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func title(_ kind: TimelineEvent.Kind) -> LocalizedStringKey {
        switch kind {
        case .boarding: "Boarding (assumed)"
        case .departure: "Departure"
        case .arrival: "Arrival"
        }
    }

    @ViewBuilder
    private func bookingSection(_ flight: Flight) -> some View {
        if let booking = flight.booking {
            Section("Your booking") {
                if let seat = booking.seat { LabeledContent("Seat", value: seat) }
                if let code = booking.confirmationCode {
                    LabeledContent("Confirmation code") { Text(code).textSelection(.enabled) }
                }
                if let cabin = booking.cabin { LabeledContent("Cabin", value: cabin.title) }
                if let tags = booking.tags { LabeledContent("Tags", value: tags.joined(separator: ", ")) }
            }
        }
    }

    @ViewBuilder
    private func detailsSection(_ flight: Flight) -> some View {
        let rows: [(LocalizedStringKey, String?)] = [
            ("Departure terminal", flight.origin.terminal),
            ("Departure gate", flight.origin.gate),
            ("Arrival terminal", flight.destination.terminal),
            ("Arrival gate", flight.destination.gate),
            ("Baggage claim", flight.baggageClaim),
            ("Tail number", flight.registration),
        ]
        if rows.contains(where: { $0.1 != nil }) {
            Section("Details") {
                if let tail = flight.registration {
                    AircraftTypeRow(registration: tail, tracker: services.tracker)
                }
                ForEach(rows.indices, id: \.self) { index in
                    if let value = rows[index].1 {
                        LabeledContent(rows[index].0, value: value)
                    }
                }
                gateLink(flight.origin)
                gateLink(flight.destination)
            }
        }
        if let tail = flight.registration {
            AircraftPhotoSection(registration: tail).id(tail)
        }
    }

    @ViewBuilder
    private func gateLink(_ end: FlightEndpoint) -> some View {
        if let gate = end.gate {
            NavigationLink {
                AirportLayoutView(airport: end.airport, source: services.airportPages.layout, highlight: gate)
            } label: {
                Label("Find gate \(gate) at \(end.airport.code)", systemImage: "map")
            }
        }
    }
}

/// The make and model behind a tail number. Shows nothing until the registry answers.
private struct AircraftTypeRow: View {
    let registration: String
    let tracker: FlightTracker
    @State private var type: String?

    var body: some View {
        LabeledContent("Aircraft", value: type ?? "—")
            .task(id: registration) {
                type = nil
                type = try? await tracker.registryEntry(registration: registration)?.description
            }
    }
}

private struct NotesEditor: View {
    @Environment(\.modelContext) private var context
    let id: UUID
    @State private var text: String

    init(id: UUID, notes: String) {
        self.id = id
        _text = State(initialValue: notes)
    }

    var body: some View {
        TextField("Notes", text: $text, axis: .vertical)
            .lineLimit(2...8)
            .onChange(of: text) { try? FlightStore(context: context).setNotes(text, flight: id) }
    }
}
