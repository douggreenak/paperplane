import PaperplaneCore
import SwiftUI

/// One airline: its codes and hubs, and its aircraft in the air when asked.
public struct AirlinePage<HubRow: View, Extra: View>: View {
    @State private var traffic: AircraftSnapshot?
    @State private var isLoading = false
    @State private var failed = false
    private let profile: AirlineProfile
    private let provider: any FlightDataProvider
    private let airports: AirportDatabase
    private let onSelect: ((AircraftState) -> Void)?
    private let hubRow: (Airport) -> HubRow
    private let extra: Extra

    /// Aircraft listed. The count covers all of them.
    private static var listed: Int { 50 }

    /// `onSelect` makes aircraft in the air tappable.
    public init(
        profile: AirlineProfile,
        provider: any FlightDataProvider,
        airports: AirportDatabase = .bundled,
        onSelect: ((AircraftState) -> Void)? = nil,
        @ViewBuilder hubRow: @escaping (Airport) -> HubRow,
        @ViewBuilder extra: () -> Extra
    ) {
        self.profile = profile
        self.provider = provider
        self.airports = airports
        self.onSelect = onSelect
        self.hubRow = hubRow
        self.extra = extra()
    }

    public var body: some View {
        let airline = profile.airline
        Form {
            Section {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(airline.name).font(.title2.bold())
                    if let country = airline.country {
                        Text(country).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                if let code = airline.iata { LabeledContent("IATA", value: code) }
                if let code = airline.icao { LabeledContent("ICAO", value: code) }
                if let callsign = airline.radioCallsign { LabeledContent("Radio callsign", value: callsign) }
                if let website = profile.website { Link("Website", destination: website) }
            }
            let hubs = profile.hubs.compactMap { airports.airport(code: $0) }
            if !hubs.isEmpty {
                Section("Hubs") {
                    ForEach(hubs, id: \.self) { hubRow($0) }
                }
            }
            extra
            if let code = airline.iata { AirlineOnTimeSection(carrier: code) }
            if let icao = airline.icao {
                airborne(icao)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(airline.iata ?? airline.icao ?? airline.name)
    }

    private func airborne(_ icao: String) -> some View {
        Section {
            if let traffic {
                LabeledContent("Aircraft found", value: traffic.aircraft.count.formatted())
                ForEach(traffic.aircraft.prefix(Self.listed)) { state in
                    if let onSelect {
                        Button {
                            onSelect(state)
                        } label: {
                            row(state)
                        }
                        .buttonStyle(.plain)
                    } else {
                        row(state)
                    }
                }
                if traffic.aircraft.count > Self.listed {
                    Text("\(traffic.aircraft.count - Self.listed) more not listed").foregroundStyle(.secondary)
                }
            }
            if isLoading {
                ProgressView()
            } else {
                Button(traffic == nil ? "Find aircraft in the air" : "Look again") {
                    Task { await load(icao) }
                }
            }
            if failed {
                Text("The flight feeds didn't answer.").foregroundStyle(.secondary)
            }
        } header: {
            Text("In the air now")
        } footer: {
            Text(
                traffic?.isComplete == false
                    ? "The feeds could only cover part of the world, so there are probably more."
                    : "Aircraft using \(icao) callsigns that the free feeds can see. This isn't the whole fleet.")
        }
    }

    private func row(_ state: AircraftState) -> some View {
        HStack {
            Text(state.callsign ?? state.id.value.uppercased()).font(Typography.value)
            Spacer()
            Text([state.aircraft.typeCode, state.aircraft.registration].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func load(_ icao: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            traffic = try await provider.aircraft(ofAirline: icao)
            failed = false
        } catch {
            failed = true
        }
    }
}
