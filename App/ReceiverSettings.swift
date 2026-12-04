import PaperplaneCore
import SwiftUI

struct ReceiverSettings: View {
    @AppStorage("receiver") private var saved = ""
    @State private var address = ""
    @State private var result: String?
    @State private var isTesting = false

    var body: some View {
        Form {
            Section {
                TextField("Address, e.g. 192.168.1.20 or pi.local:8080", text: $address)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    #endif
            } footer: {
                Text("readsb, dump1090 and tar1090 receivers are supported. Paperplane only reads from it.")
            }
            Section {
                Button("Test and use") { Task { await test() } }
                    .disabled(LocalReceiverProvider.url(from: address) == nil || isTesting)
                if !saved.isEmpty {
                    Button("Stop using", role: .destructive) {
                        saved = ""
                        result = nil
                    }
                }
                if isTesting {
                    ProgressView()
                } else if let result {
                    Text(result).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("My Receiver")
        .onAppear { address = saved }
    }

    private func test() async {
        guard let url = LocalReceiverProvider.url(from: address) else { return }
        isTesting = true
        defer { isTesting = false }
        do {
            let snapshot = try await LocalReceiverProvider(url: url).snapshot(in: .world)
            saved = address.trimmingCharacters(in: .whitespacesAndNewlines)
            result = "Connected. \(snapshot.aircraft.count) aircraft with positions."
        } catch {
            result = "Couldn't read \(url.absoluteString)"
        }
    }
}
