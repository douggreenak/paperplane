import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Shows what an import found before anything is saved.
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var records: [FollowedFlight]
    let candidates: [ImportCandidate]
    let services: FlightServices

    /// Chosen once on appearance so rows don't change state as flights are saved.
    @State private var review: ImportReview?
    @State private var editing: ImportCandidate?
    @State private var finished: Set<UUID> = []
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(review?.rows ?? []) { row in
                    view(row)
                }
            }
            .overlay {
                if candidates.isEmpty {
                    ContentUnavailableView(
                        "No Flights Found", systemImage: "magnifyingglass",
                        description: Text("A flight needs a flight number and both airport codes."))
                }
            }
            .navigationTitle("Import")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(pending.count)") { addAll() }
                        .disabled(pending.isEmpty)
                }
            }
            .sheet(item: $editing) { candidate in
                FlightEditor(
                    services: services, draft: candidate.draft(using: services.airports).draft, notes: candidate.notes
                ) {
                    finished.insert(candidate.id)
                }
            }
            .alert("Some flights couldn't be saved", isPresented: $saveFailed) {}
        }
        .task {
            review = ImportReview(
                candidates, existing: records.compactMap { try? $0.flight() }, airports: services.airports)
        }
        #if os(macOS)
            .frame(minWidth: 480, minHeight: 480)
        #endif
    }

    private var pending: [(flight: Flight, notes: String)] {
        guard let review else { return [] }
        return review.ready.filter { item in !records.contains { $0.flightID == item.flight.id } }
    }

    private func view(_ row: ImportReview.Row) -> some View {
        let c = row.candidate
        return HStack {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text("\(c.number) · \(c.originCode) → \(c.destinationCode)").font(.headline)
                Text(describe(row)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if finished.contains(c.id) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.onTime)
                    .accessibilityLabel("Added")
            } else if row.state == .needsTimes || row.state == .needsAttention {
                Button("Review") { editing = c }.buttonStyle(.bordered)
            }
        }
    }

    private func describe(_ row: ImportReview.Row) -> String {
        switch row.state {
        case .ready(let flight):
            let when = flight.departureTime.map {
                "\(FlightFormat.day($0, at: flight.origin.airport)), \(FlightFormat.time($0, at: flight.origin.airport))"
            }
            return records.contains { $0.flightID == flight.id } ? "Added" : when ?? "Ready"
        case .needsTimes: return "Check the times before adding"
        case .alreadyAdded: return "Already in your flights"
        case .needsAttention: return "Needs an airport or time zone"
        }
    }

    private func addAll() {
        let store = FlightStore(context: context)
        for item in pending {
            do {
                try store.follow(item.flight)
                if !item.notes.isEmpty { try store.setNotes(item.notes, flight: item.flight.id) }
            } catch {
                saveFailed = true
            }
        }
    }
}
