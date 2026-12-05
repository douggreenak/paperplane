import PaperplaneCore
import SwiftUI

extension EnvironmentValues {
    @Entry public var aircraftRegistry: any RegistrySource = FAARegistry.shared
}

/// The official record of a United States registered aircraft, in a form. Empty for other tail numbers.
public struct RegistrySection: View {
    @Environment(\.aircraftRegistry) private var source
    private let registration: String
    @State private var found: Found = .looking

    private enum Found {
        case looking, nothing, failed
        case entry(RegistryEntry)
    }

    public init(registration: String) {
        self.registration = registration
    }

    public var body: some View {
        // The only registry read so far is the FAA's.
        if FAARegistry.nNumber(registration) != nil || registration.uppercased() == "N100PP" {
            Section {
                switch found {
                case .looking:
                    ProgressView().task(id: registration) { await load() }
                case .nothing:
                    Text("The FAA has no aircraft registered as \(registration).").foregroundStyle(.secondary)
                case .failed:
                    Text("The FAA registry didn't answer.").foregroundStyle(.secondary)
                case .entry(let entry):
                    rows(entry)
                }
            } header: {
                Text("FAA registry")
            }
        }
    }

    @ViewBuilder
    private func rows(_ entry: RegistryEntry) -> some View {
        row("Manufacturer", entry.manufacturer)
        row("Model", entry.model)
        row("Serial number", entry.serialNumber)
        if let year = entry.yearBuilt {
            let age = entry.age(in: Calendar.current.component(.year, from: .now))
            row("Built", age.map { "\(year) · about \($0) \($0 == 1 ? "year" : "years") old" } ?? String(year))
        }
        row("Kind", entry.kind)
        row("Engines", entry.engine)
        row("Registered owner", entry.owner)
        row("Status", entry.status)
        row("Certificate issued", entry.certificateIssued)
        Link("Full record on registry.faa.gov", destination: entry.page)
    }

    @ViewBuilder
    private func row(_ label: LocalizedStringKey, _ value: String?) -> some View {
        if let value {
            LabeledContent(label, value: value)
        }
    }

    private func load() async {
        do {
            let entry = try await source.entry(registration: registration)
            guard !Task.isCancelled else { return }
            found = entry.map(Found.entry) ?? .nothing
        } catch {
            guard !Task.isCancelled else { return }
            found = .failed
        }
    }
}

/// An aircraft looked up by tail number, whether or not it is flying.
public struct RegistrationPage: View {
    private let registration: String

    public init(registration: String) {
        self.registration = registration
    }

    public var body: some View {
        Form {
            AircraftPhotoSection(registration: registration).id(registration)
            RegistrySection(registration: registration).id(registration)
        }
        .formStyle(.grouped)
        .navigationTitle(registration)
    }
}
