import PaperplaneCore
import SwiftUI

#if os(iOS)
    import ActivityKit
#endif

/// Per-flight reminder and Lock Screen controls.
struct GlanceSection: View {
    let flight: Flight
    let now: Date
    @AppStorage("mutedFlights") private var muted = ""
    #if os(iOS)
        @State private var activityID: String?
        @State private var activityFailed = false
    #endif

    var body: some View {
        if let glance = GlanceFlight(flight), glance.arrival > now, !glance.isCancelled {
            Section("Alerts") {
                Toggle("Reminders for this flight", isOn: reminders)
                #if os(iOS)
                    lockScreen(glance)
                #endif
            }
        }
    }

    private var reminders: Binding<Bool> {
        let id = flight.id.uuidString
        return Binding(
            get: { !muted.split(separator: ",").contains(Substring(id)) },
            set: { isOn in
                var ids = muted.split(separator: ",").map(String.init).filter { $0 != id }
                if !isOn { ids.append(id) }
                muted = ids.joined(separator: ",")
            })
    }

    #if os(iOS)
        @ViewBuilder
        private func lockScreen(_ glance: GlanceFlight) -> some View {
            // Activities last a few hours, so only offer them close to the flight.
            if glance.departure.timeIntervalSince(now) < 8 * 3600 {
                if activityID == nil {
                    Button("Show on Lock Screen", systemImage: "lock.iphone") { start(glance) }
                        .onAppear(perform: find)
                } else {
                    Button("Remove from Lock Screen", systemImage: "xmark.circle") { Task { await stop() } }
                }
                if activityFailed {
                    Text("Live Activities couldn't be started. Check they're allowed in Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        private func find() {
            activityID =
                Activity<FlightActivityAttributes>.activities
                .first { $0.attributes.flightID == flight.id.uuidString }?.id
        }

        private func start(_ glance: GlanceFlight) {
            do {
                activityID = try Activity.request(
                    attributes: FlightActivityAttributes(flightID: glance.id.uuidString),
                    content: ActivityContent(state: .init(flight: glance), staleDate: glance.arrival)
                ).id
                activityFailed = false
            } catch {
                activityFailed = true
            }
        }

        private func stop() async {
            for activity in Activity<FlightActivityAttributes>.activities where activity.id == activityID {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            activityID = nil
        }
    #endif
}
