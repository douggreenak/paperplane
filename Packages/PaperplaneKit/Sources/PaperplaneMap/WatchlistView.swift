import PaperplaneCore
import SwiftUI

struct WatchlistView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    @AppStorage("watchlist") private var storage = "[]"
    @State private var searching: ICAO24?
    @State private var message: String?

    var body: some View {
        let list = Watchlist(json: storage)
        NavigationStack {
            List {
                if let message {
                    Text(message).foregroundStyle(.secondary)
                }
                ForEach(list.grouped, id: \.group) { section in
                    Section(section.group.isEmpty ? "Aircraft" : section.group) {
                        ForEach(section.items) { item in
                            row(item)
                        }
                    }
                }
            }
            .overlay {
                if list.items.isEmpty {
                    ContentUnavailableView(
                        "Nothing Watched", systemImage: "star",
                        description: Text("Select an aircraft, open its details and choose Watch."))
                }
            }
            .navigationTitle("Watchlist")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheetSizing()
    }

    private func row(_ item: WatchedAircraft) -> some View {
        Button {
            Task { await find(item) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(item.label).font(.headline)
                    Text(item.icao24.value.uppercased()).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if searching == item.icao24 {
                    ProgressView()
                } else if let state = model.aircraft[item.icao24] {
                    Text(state.onGround ? "On the ground" : "Airborne").font(.caption).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "location.magnifyingglass").foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
        }
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    private func remove(_ item: WatchedAircraft) {
        var list = Watchlist(json: storage)
        list.remove(item.icao24)
        storage = list.json
    }

    private func find(_ item: WatchedAircraft) async {
        guard searching == nil else { return }
        searching = item.icao24
        defer { searching = nil }
        message = nil
        do {
            if let state = try await model.locate(item) {
                model.focus(on: state)
                dismiss()
            } else {
                message = "\(item.label) isn't being received right now."
            }
        } catch {
            message = LiveMapModel.describe(error)
        }
    }
}

struct EmergencyView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    @State private var worldwide: [AircraftState]?
    @State private var isSearching = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    rows(model.emergencies, empty: "None among the aircraft on the map.")
                } header: {
                    Text("On the map")
                } footer: {
                    Text("Emergency codes are sometimes set by mistake or during tests.")
                }
                Section("Worldwide") {
                    if isSearching {
                        ProgressView()
                    } else if let worldwide {
                        rows(worldwide, empty: "None being received.")
                        Button("Check again") { Task { await search() } }
                    } else {
                        Button("Check worldwide") { Task { await search() } }
                    }
                    if let failure {
                        Text(failure).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Emergencies")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheetSizing()
    }

    @ViewBuilder
    private func rows(_ states: [AircraftState], empty: LocalizedStringKey) -> some View {
        if states.isEmpty {
            Text(empty).foregroundStyle(.secondary)
        }
        ForEach(states) { state in
            Button {
                model.focus(on: state)
                dismiss()
            } label: {
                AircraftRow(state: state, detail: state.emergency?.title ?? "")
            }
            .buttonStyle(.plain)
        }
    }

    private func search() async {
        isSearching = true
        defer { isSearching = false }
        do {
            worldwide = try await model.worldwideEmergencies()
            failure = nil
        } catch {
            failure = LiveMapModel.describe(error)
        }
    }
}
