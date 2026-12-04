import PaperplaneCore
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

    init(model: LiveMapModel, state: AircraftState) {
        self.model = model
        _state = State(initialValue: state)
    }

    var body: some View {
        NavigationStack {
            Form {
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
                if let airline {
                    // The airline is inferred from the callsign.
                    Section("Airline") {
                        row("Name", airline.name)
                        row("ICAO", airline.icao)
                        row("IATA", airline.iata)
                        row("Radio callsign", airline.radioCallsign)
                        row("Country", airline.country)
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
            .task { await load() }
        }
        .sheetSizing()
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
