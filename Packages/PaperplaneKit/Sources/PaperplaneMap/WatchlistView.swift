import PaperplaneCore
import SwiftUI

struct WatchlistView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    @AppStorage("watchlist") private var storage = "[]"
    @State private var searching: ICAO24?
    @State private var message: String?
    @State private var tail = ""
    @State private var group = ""
    @State private var isAdding = false

    var body: some View {
        let list = Watchlist(json: storage)
        NavigationStack {
            List {
                Section("Add by tail number") {
                    TextField("Tail number (e.g. N619AS)", text: $tail)
                        .autocorrectionDisabled()
                    TextField("Group or fleet (optional)", text: $group)
                    Button("Watch") { Task { await add() } }
                        .disabled(tail.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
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
                        .accessibilityLabel("Not on the map")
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

    private func add() async {
        isAdding = true
        defer { isAdding = false }
        let wanted = tail
        do {
            guard var found = try await model.watchable(registration: wanted) else {
                message = "No aircraft is registered as \(wanted.uppercased())."
                return
            }
            found.group = group.trimmingCharacters(in: .whitespaces)
            var list = Watchlist(json: storage)
            list.add(found)
            storage = list.json
            tail = ""
            message = nil
        } catch {
            message = LiveMapModel.describe(error)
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
    @AppStorage("notifiesEmergencies") private var notifies = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Notify me of new ones", isOn: $notifies)
                } footer: {
                    Text("Only while Paperplane is open, and only for aircraft in the area on the map.")
                }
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
            .task(id: notifies) {
                if notifies { await EmergencyNotifier.requestPermission() }
            }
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
