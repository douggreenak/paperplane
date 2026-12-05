import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Connecting to the user's own server.
public struct ServerSettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var address = ServerAccount.shared.address
    @State private var token = ""
    @State private var failure: String?
    @State private var isWorking = false
    @State private var status: ServerStatus?

    public init() {}

    public var body: some View {
        let account = ServerAccount.shared
        Form {
            if let client = account.client {
                Section {
                    LabeledContent("Address", value: client.baseURL.absoluteString)
                    if let synced = account.lastSynced {
                        LabeledContent("Last synced") { Text(synced, style: .relative) }
                    }
                    if let problem = account.problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                    }
                    Button("Sync now") {
                        Task {
                            await account.refresh(store: FlightStore(context: context))
                            await loadStatus()
                        }
                    }
                    Button("Disconnect", role: .destructive) {
                        account.disconnect()
                        status = nil
                    }
                } footer: {
                    Text("Disconnecting keeps your flights, both here and on the server.")
                }
                if let status {
                    Section("Server") {
                        LabeledContent("Flights", value: String(status.flights))
                        LabeledContent("Records area traffic", value: status.recordsTraffic ? "Yes" : "No")
                        LabeledContent(
                            "History kept",
                            value: Int64(status.historyBytes).formatted(.byteCount(style: .file)))
                        if status.accuracy.scored > 0, let error = status.accuracy.meanError {
                            LabeledContent(
                                "Delay estimates",
                                value: "\(status.accuracy.scored) checked, off by \(Int(error / 60)) min on average")
                        }
                        if let error = status.lastError {
                            Text(error).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Section {
                    TextField("Address", text: $address, prompt: Text("https://server.example"))
                        .autocorrectionDisabled()
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                        #endif
                    SecureField("Access token", text: $token)
                    Button("Connect") { Task { await connect() } }
                        .disabled(address.isEmpty || token.isEmpty || isWorking)
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle")
                    }
                } footer: {
                    Text(
                        "Your flights, including seats, booking codes and notes, are copied to this server. Use https "
                            + "unless it is on your own network. How to run one is in the project's Server folder.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("My Server")
        .task { await loadStatus() }
    }

    private func loadStatus() async {
        status = try? await ServerAccount.shared.client?.status()
    }

    private func connect() async {
        isWorking = true
        defer { isWorking = false }
        failure = await ServerAccount.shared.connect(address: address, token: token)
        if failure == nil {
            token = ""
            await ServerAccount.shared.refresh(store: FlightStore(context: context))
            await loadStatus()
        }
    }
}

/// What the server has seen of one flight, and sharing it.
struct ServerFlightSection: View {
    let flight: Flight
    @State private var link: URL?
    @State private var failed = false

    var body: some View {
        let account = ServerAccount.shared
        if let client = account.client {
            Section {
                if let seen = account.observations[flight.id] {
                    observation(seen)
                } else {
                    Text("Nothing from your server yet.").foregroundStyle(.secondary)
                }
                ForEach(account.events.filter { $0.flightID == flight.id }.suffix(4).reversed()) { event in
                    VStack(alignment: .leading) {
                        Text(event.title)
                        Text("\(event.detail) \(event.time.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                NavigationLink("Play back recorded path") {
                    TrackPlaybackView(flight: flight.id, title: flight.number)
                }
                if let link {
                    ShareLink("Send the live link", item: link)
                    Button("Turn the link off", role: .destructive) {
                        Task {
                            do {
                                try await client.stopSharing(flight: flight.id)
                                self.link = nil
                                failed = false
                            } catch {
                                failed = true
                            }
                        }
                    }
                } else {
                    Button("Make a live link", systemImage: "link") {
                        Task {
                            do {
                                link = try await client.share(flight: flight.id)
                                failed = false
                            } catch {
                                failed = true
                            }
                        }
                    }
                }
                if failed {
                    Label("Your server didn't do that.", systemImage: "exclamationmark.triangle")
                }
            } header: {
                Text("Your server")
            } footer: {
                Text(
                    "Anyone with a live link who can reach your server sees the flight, its times and position, but not "
                        + "your booking or notes. The link ends a day after arrival.")
            }
        }
    }

    @ViewBuilder
    private func observation(_ seen: FlightObservation) -> some View {
        if let departed = seen.departed {
            LabeledContent("Seen airborne", value: FlightFormat.time(departed, at: flight.origin.airport))
        } else if let prediction = seen.prediction {
            LabeledContent(
                "Delay estimate",
                value: prediction.delay > 0 ? "About \(Int(prediction.delay / 60)) min" : "Nothing suggests one")
            ForEach(prediction.reasons, id: \.self) { reason in
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }
        if let landed = seen.landed {
            LabeledContent(
                seen.landingIsAssumed ? "Probably landed" : "Landed",
                value: FlightFormat.time(landed, at: flight.destination.airport))
        } else if let arrival = seen.estimatedArrival {
            LabeledContent("Estimated arrival", value: FlightFormat.time(arrival, at: flight.destination.airport))
        }
    }
}
