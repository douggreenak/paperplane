import PaperplaneCore
import SwiftData
import SwiftUI

struct TripsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.createdAt, order: .reverse) private var trips: [Trip]
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("New trip") {
                    TextField("Name", text: $newName)
                        .onSubmit(create)
                    Button("Create", action: create)
                        .disabled(trimmedName.isEmpty)
                }
                Section {
                    ForEach(trips) { trip in
                        TripRow(trip: trip)
                    }
                } footer: {
                    Text("Choose a flight's trip when adding or editing it. Deleting a trip keeps its flights.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Trips")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    private var trimmedName: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func create() {
        guard !trimmedName.isEmpty else { return }
        _ = try? FlightStore(context: context).createTrip(named: trimmedName)
        newName = ""
    }
}

private struct TripRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var trip: Trip

    var body: some View {
        VStack(alignment: .leading) {
            TextField("Name", text: $trip.name)
                .font(.headline)
            TextField("Notes", text: $trip.notes, axis: .vertical)
            Text(summary).font(.caption).foregroundStyle(.secondary)
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
        .contextMenu {
            Button("Delete Trip", systemImage: "trash", role: .destructive, action: delete)
        }
    }

    private var summary: String {
        let flights = (trip.flights ?? []).compactMap(FlightItem.init).sorted {
            $0.record.departure < $1.record.departure
        }
        guard !flights.isEmpty else { return "No flights" }
        return flights.map { "\($0.flight.origin.airport.code)–\($0.flight.destination.airport.code)" }
            .joined(separator: ", ")
    }

    private func delete() {
        try? FlightStore(context: context).delete(trip)
    }
}
