import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Adds a flight, or edits one when `flight` is given.
struct FlightEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.createdAt, order: .reverse) private var trips: [Trip]
    private let services: FlightServices
    private let isNew: Bool

    @State private var draft: FlightDraft
    @State private var tripID: UUID?
    @State private var lookupMessage: String?
    @State private var isLookingUp = false
    @State private var saveFailed = false
    private var notes = ""
    private var saved: () -> Void = {}

    init(services: FlightServices, flight: Flight? = nil, tripID: UUID? = nil, number: String = "") {
        self.services = services
        isNew = flight == nil
        var initial = flight.map(FlightDraft.init(editing:)) ?? FlightDraft()
        if flight == nil { initial.number = number }
        _draft = State(initialValue: initial)
        _tripID = State(initialValue: tripID)
    }

    /// Finishes adding an imported flight.
    init(services: FlightServices, draft: FlightDraft, notes: String, saved: @escaping () -> Void) {
        self.services = services
        isNew = true
        _draft = State(initialValue: draft)
        _tripID = State(initialValue: nil)
        self.notes = notes
        self.saved = saved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Flight number (e.g. AS65)", text: $draft.number)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("flightNumber")
                    Button("Fill in the usual route") { Task { await fillRoute() } }
                        .disabled(draft.normalizedNumber.isEmpty || isLookingUp)
                } footer: {
                    Text(lookupMessage ?? "Free sources don't publish schedules, so you enter the times.")
                }
                Section("Route") {
                    airportRow("From", \.origin)
                    airportRow("To", \.destination)
                }
                Section("Times, local to each airport") {
                    timePicker("Departs", $draft.departureWall)
                    timePicker("Arrives", $draft.arrivalWall)
                    if let duration = draft.duration, duration > 0 {
                        LabeledContent("Duration", value: FlightFormat.duration(duration))
                    }
                }
                Section("Your booking") {
                    field("Seat", $draft.seat, hint: "Optional")
                    field("Confirmation code", $draft.confirmationCode, hint: "Optional")
                    Picker("Cabin", selection: $draft.cabin) {
                        Text("Not set").tag(CabinClass?.none)
                        ForEach(CabinClass.allCases, id: \.self) { Text($0.title).tag(CabinClass?.some($0)) }
                    }
                    field("Tags", $draft.tags, hint: "Separate with commas")
                }
                .autocorrectionDisabled()
                if !isNew {
                    Section("Changes") {
                        updatedTime("New departure time", $draft.departureEstimatedWall, from: draft.departureWall)
                        updatedTime("Actual departure", $draft.departureActualWall, from: draft.departureWall)
                        updatedTime("New arrival time", $draft.arrivalEstimatedWall, from: draft.arrivalWall)
                        updatedTime("Actual arrival", $draft.arrivalActualWall, from: draft.arrivalWall)
                    }
                }
                Section("Details") {
                    field("Tail number", $draft.registration, hint: "To find your plane")
                    field("Departure terminal", $draft.departureTerminal, hint: "Optional")
                    field("Departure gate", $draft.departureGate, hint: "Optional")
                    field("Arrival terminal", $draft.arrivalTerminal, hint: "Optional")
                    field("Arrival gate", $draft.arrivalGate, hint: "Optional")
                    field("Baggage claim", $draft.baggageClaim, hint: "Optional")
                    Picker("Trip", selection: $tripID) {
                        Text("None").tag(UUID?.none)
                        ForEach(trips) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if !isNew {
                        Toggle("Cancelled", isOn: $draft.isCancelled)
                    }
                }
                .autocorrectionDisabled()
                if let problem = visibleProblem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Add Flight" : "Edit Flight")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!draft.problems.isEmpty)
                }
            }
            .alert("Couldn't save the flight", isPresented: $saveFailed) {}
        }
        #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private func airportRow(_ title: LocalizedStringKey, _ end: WritableKeyPath<FlightDraft, Airport?>) -> some View {
        NavigationLink {
            AirportPicker(airports: services.airports) { picked in
                draft[keyPath: end] = picked
                Task {
                    let completed = await services.complete(picked)
                    // Another airport may have been chosen while the time zone was being looked up.
                    if draft[keyPath: end] == picked { draft[keyPath: end] = completed }
                }
            }
        } label: {
            LabeledContent(title) {
                Text(draft[keyPath: end].map { "\($0.code) · \($0.city ?? $0.name)" } ?? "Choose")
            }
        }
    }

    private func timePicker(_ title: LocalizedStringKey, _ wall: Binding<Date>) -> some View {
        // The picker works in UTC so that the wall time doesn't shift when the airport changes.
        DatePicker(title, selection: wall)
            .environment(\.timeZone, WallClock.utc)
    }

    /// A text field whose name stays visible once it's filled in.
    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, hint: LocalizedStringKey) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(hint))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
        }
    }

    /// A time that's only there once switched on.
    @ViewBuilder
    private func updatedTime(_ title: LocalizedStringKey, _ time: Binding<Date?>, from planned: Date) -> some View {
        Toggle(
            title,
            isOn: Binding(get: { time.wrappedValue != nil }, set: { time.wrappedValue = $0 ? planned : nil }))
        if time.wrappedValue != nil {
            // The switch above already names it.
            timePicker(title, Binding(get: { time.wrappedValue ?? planned }, set: { time.wrappedValue = $0 }))
                .labelsHidden()
        }
    }

    /// Missing fields are obvious from the form; only explain the less obvious problems.
    private var visibleProblem: String? {
        for problem in draft.problems {
            switch problem {
            case .sameAirport: return "Departure and arrival airports are the same."
            case .missingTimeZone(let airport):
                return "The time zone for \(airport.code) couldn't be found. Connect to the internet and pick it again."
            case .arrivalNotAfterDeparture: return "Arrival must be after departure."
            case .tooLong: return "That flight would last more than a day. Check the dates."
            case .updatedTimesOutOfOrder: return "The updated arrival must be after the departure."
            case .missingNumber, .missingOrigin, .missingDestination: continue
            }
        }
        return nil
    }

    private func fillRoute() async {
        isLookingUp = true
        defer { isLookingUp = false }
        let number = draft.normalizedNumber
        do {
            guard let found = try await services.tracker.route(forFlightNumber: number) else {
                lookupMessage = "No route found for \(number). Choose the airports below."
                return
            }
            async let origin = services.resolve(found.route.origin)
            async let destination = services.resolve(found.route.destination)
            let airports = await (origin, destination)
            guard number == draft.normalizedNumber else { return }
            (draft.origin, draft.destination) = airports
            draft.callsign = found.callsign
            draft.airline = found.route.airline
            lookupMessage = "This is the usual route for \(found.callsign). Check it matches your booking."
        } catch {
            lookupMessage = "The route lookup isn't available. Choose the airports below."
        }
    }

    private func save() {
        guard let flight = draft.makeFlight() else { return }
        let store = FlightStore(context: context)
        do {
            try store.follow(flight)
            try store.assign(flight: flight.id, to: trips.first { $0.id == tripID })
            if !notes.isEmpty { try store.setNotes(notes, flight: flight.id) }
            saved()
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
