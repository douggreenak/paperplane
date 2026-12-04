import PaperplaneCore
import SwiftUI

struct FilterView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: AircraftFilter
    let units: UnitSystem
    /// Called with a newly chosen airport so the map can show it.
    var show: (Airport) -> Void = { _ in }
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Airline code (ICAO, e.g. ASA)", text: $filter.airline)
                    TextField("Callsign", text: $filter.callsign)
                    TextField("Registration", text: $filter.registration)
                    TextField("Aircraft type (e.g. B738)", text: $filter.typeCode)
                }
                .autocorrectionDisabled()
                Section("Near an airport") {
                    TextField("Airport code (e.g. ANC)", text: $code)
                        .autocorrectionDisabled()
                        .onChange(of: code) { choose() }
                    if let airport = filter.airport {
                        LabeledContent(airport.name, value: airport.code)
                    }
                }
                Section("Altitude (\(altitudeUnit.name))") {
                    bound("Minimum", $filter.minimumAltitude, scale: altitudeUnit.meters)
                    bound("Maximum", $filter.maximumAltitude, scale: altitudeUnit.meters)
                }
                Section("Speed (\(speedUnit.name))") {
                    bound("Minimum", $filter.minimumSpeed, scale: speedUnit.metersPerSecond)
                    bound("Maximum", $filter.maximumSpeed, scale: speedUnit.metersPerSecond)
                }
                Section("Show") {
                    Toggle("Military only", isOn: $filter.militaryOnly)
                    Toggle("Hide ground traffic", isOn: $filter.hidesGroundTraffic)
                }
                Section("Categories (all when none are chosen)") {
                    ForEach(AircraftCategory.allCases, id: \.self) { category in
                        Toggle(category.title, isOn: contains(category))
                    }
                }
            }
            .formStyle(.grouped)
            .onAppear { code = filter.airport?.code ?? "" }
            .navigationTitle("Filters")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        filter = AircraftFilter()
                        code = ""
                    }
                    .disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheetSizing()
    }

    private func choose() {
        let found = AirportDatabase.bundled.airport(code: code)
        // Half typed codes leave no filter rather than the previous one.
        guard found != filter.airport else { return }
        filter.airport = found
        if let found { show(found) }
    }

    private var altitudeUnit: (name: String, meters: Double) {
        units == .metric ? ("m", 1) : ("ft", UnitConversion.metersPerFoot)
    }

    private var speedUnit: (name: String, metersPerSecond: Double) {
        switch units {
        case .aviation: ("kt", UnitConversion.metersPerSecondPerKnot)
        case .metric: ("km/h", 1 / 3.6)
        case .imperial: ("mph", 0.44704)
        }
    }

    /// A numeric field in display units over a value stored in SI.
    private func bound(_ title: LocalizedStringKey, _ value: Binding<Double?>, scale: Double) -> some View {
        let shown = Binding<Double?>(
            get: { value.wrappedValue.map { ($0 / scale).rounded() } },
            set: { value.wrappedValue = $0.map { $0 * scale } }
        )
        return LabeledContent(title) {
            TextField("Any", value: shown, format: .number)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
        }
    }

    private func contains(_ category: AircraftCategory) -> Binding<Bool> {
        Binding(
            get: { filter.categories.contains(category) },
            set: { isOn in
                if isOn {
                    filter.categories.insert(category)
                } else {
                    filter.categories.remove(category)
                }
            }
        )
    }
}

extension AircraftCategory {
    var title: LocalizedStringKey {
        switch self {
        case .light: "Light"
        case .small: "Small"
        case .large: "Large"
        case .heavy: "Heavy"
        case .highPerformance: "High performance"
        case .rotorcraft: "Helicopters"
        case .glider: "Gliders"
        case .lighterThanAir: "Balloons and airships"
        case .unmanned: "Drones"
        case .surfaceVehicle: "Ground vehicles"
        case .unknown: "Unknown"
        }
    }
}
