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
    /// The aircraft as last seen on a feed, which can name a tail number the flight doesn't record.
    @State private var seen: AircraftState?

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
                    hero(flight, now: now)
                        .listRowInsets(EdgeInsets())
                }
                if flight.isLiveTrackable(at: now) {
                    LiveFlightSection(flight: flight, tracker: services.tracker, units: units) { seen = $0 }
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

    private func tail(_ flight: Flight) -> String? { flight.registration ?? seen?.aircraft.registration }

    private func hero(_ flight: Flight, now: Date) -> some View {
        let registration = tail(flight)
        return VStack(spacing: 0) {
            AircraftBanner(registration: registration) {
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    HStack {
                        Text(flight.airline?.name ?? "Flight").font(.subheadline.weight(.medium))
                        Spacer()
                        StatusBadge(flight.expectedStatus(at: now))
                    }
                    Spacer()
                    Text(flight.number).font(.system(.largeTitle, design: .rounded, weight: .bold))
                    if let registration {
                        Text([registration, seen?.aircraft.typeCode].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Spacing.medium) {
                // Side by side there isn't room for large text, so the ends stack instead.
                let stacked = textSize.isAccessibilitySize
                let layout =
                    stacked
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.medium))
                    : AnyLayout(HStackLayout(alignment: .top))
                layout {
                    endpoint(flight.origin, time: flight.departureTime, alignment: .leading)
                    if !stacked { Spacer() }
                    endpoint(flight.destination, time: flight.arrivalTime, alignment: stacked ? .leading : .trailing)
                }
                let progress = progress(of: flight, now: now)
                FlightProgressBar(
                    origin: flight.origin.airport.code, destination: flight.destination.airport.code,
                    fraction: progress.fraction, flown: progress.flown, remaining: progress.remaining,
                    caption: progress.caption, showsCodes: false)
                facts(flight)
                Text(
                    seen == nil
                        ? "Status is estimated from the times you entered." : "Position is from the live flight feeds."
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(Spacing.medium)
        }
    }

    /// Where the flight is along its line, from a live position when there is one and from the clock otherwise.
    private func progress(of flight: Flight, now: Date) -> (
        fraction: Double, flown: String?, remaining: String?, caption: String?
    ) {
        if let seen, flight.isLiveTrackable(at: now) {
            let live = FlightProgress(flight: flight, state: seen, now: now)
            let left = live.estimatedArrival.map { FlightFormat.duration(max(0, $0.timeIntervalSince(now))) }
            let flownTime = flight.departureTime.map { FlightFormat.duration(max(0, now.timeIntervalSince($0))) }
            return (
                live.fraction,
                [FlightFormat.distance(flight.distance * live.fraction, units: units), flownTime]
                    .compactMap { $0 }.joined(separator: " · "),
                [FlightFormat.distance(live.remaining, units: units), left].compactMap { $0 }.joined(separator: " · "),
                nil
            )
        }
        guard let departure = flight.departureTime, let arrival = flight.arrivalTime, arrival > departure else {
            return (0, nil, nil, nil)
        }
        if now < departure {
            return (
                0, nil, FlightFormat.distance(flight.distance, units: units),
                "Departs in \(FlightFormat.duration(departure.timeIntervalSince(now)))"
            )
        }
        let fraction = min(1, now.timeIntervalSince(departure) / arrival.timeIntervalSince(departure))
        return (
            fraction,
            [
                FlightFormat.distance(flight.distance * fraction, units: units),
                FlightFormat.duration(now.timeIntervalSince(departure)),
            ].joined(separator: " · "),
            now >= arrival
                ? nil
                : [
                    FlightFormat.distance(flight.distance * (1 - fraction), units: units),
                    FlightFormat.duration(arrival.timeIntervalSince(now)),
                ].joined(separator: " · "),
            "Position estimated from the schedule"
        )
    }

    /// Terminal, gate and baggage at each end, and the length of the flight.
    @ViewBuilder
    private func facts(_ flight: Flight) -> some View {
        let departing = gateText(flight.origin)
        let arriving = [gateText(flight.destination), flight.baggageClaim.map { "Baggage \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
        if departing != nil || !arriving.isEmpty || flight.duration != nil {
            MetricGrid(columns: 3) {
                Metric("Departure", value: departing)
                Metric("Arrival", value: arriving.isEmpty ? nil : arriving)
                Metric("Duration", value: flight.duration.map(FlightFormat.duration))
            }
        }
    }

    private func gateText(_ end: FlightEndpoint) -> String? {
        let parts = [end.terminal.map { "Terminal \($0)" }, end.gate.map { "Gate \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func endpoint(_ end: FlightEndpoint, time: Date?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment) {
            Text(end.airport.code).font(.largeTitle.bold())
            Text(end.airport.city ?? end.airport.name).font(.caption).foregroundStyle(.secondary)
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
