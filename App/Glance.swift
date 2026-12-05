import PaperplaneCore
import PaperplaneTrips
import SwiftData
import SwiftUI
import UserNotifications
import WidgetKit

#if os(iOS)
    import ActivityKit
#endif

/// Keeps widgets, reminders and Live Activities in step with the stored flights.
struct GlanceSync: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Query private var records: [FollowedFlight]
    @AppStorage("reminders") private var preferences = ""
    @AppStorage("mutedFlights") private var muted = ""
    @AppStorage("notificationsAllowed") private var allowed = false
    @AppStorage("units") private var units = UnitSystem.aviation

    func body(content: Content) -> some View {
        content.task(id: key) { await sync() }
            #if os(iOS)
                .onChange(of: units, initial: true) {
                    NearbyPlace.saveUnits(units)
                    WidgetCenter.shared.reloadTimelines(ofKind: "Nearby")
                }
            #endif
            #if os(macOS)
                .task(id: flights) { await keepDockBadge() }
            #endif
    }

    #if os(macOS)
        /// The Dock icon counts flights leaving in the next day.
        private func keepDockBadge() async {
            while !Task.isCancelled {
                let soon = flights.filter {
                    !$0.isCancelled && $0.departure > .now && $0.departure < .now.addingTimeInterval(86_400)
                }.count
                NSApplication.shared.dockTile.badgeLabel = soon > 0 ? String(soon) : nil
                try? await Task.sleep(for: .seconds(300))
            }
        }
    #endif

    private var flights: [GlanceFlight] {
        records.compactMap { (try? $0.flight()).flatMap(GlanceFlight.init) }.sorted { $0.departure < $1.departure }
    }

    private struct Key: Equatable {
        var flights: [GlanceFlight]
        var preferences: String
        var muted: String
        var phase: ScenePhase
        var allowed: Bool
    }

    private var key: Key {
        Key(flights: flights, preferences: preferences, muted: muted, phase: scenePhase, allowed: allowed)
    }

    private func sync() async {
        let flights = flights
        #if os(iOS)
            GlanceStore.save(flights.filter { $0.arrival > .now })
            WatchLink.shared.send(flights.filter { $0.arrival > .now })
            WidgetCenter.shared.reloadAllTimelines()
            await updateActivities(flights)
        #endif
        let mutedIDs = Set(muted.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
        await ReminderScheduler.replace(
            with: ReminderPlanner.plan(
                flights, preferences: ReminderPreferences(json: preferences), muted: mutedIDs, now: .now))
    }

    #if os(iOS)
        /// Brings running activities up to date and ends those whose flight was removed or has long landed.
        private func updateActivities(_ flights: [GlanceFlight]) async {
            for activity in Activity<FlightActivityAttributes>.activities {
                let flight = flights.first { $0.id.uuidString == activity.attributes.flightID }
                if let flight, !flight.isCancelled, flight.arrival > .now.addingTimeInterval(-3600) {
                    await activity.update(ActivityContent(state: .init(flight: flight), staleDate: flight.arrival))
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    #endif
}

enum ReminderScheduler {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Every pending notification belongs to the planner (emergency notices are delivered at once), so replacing
    /// them all is safe.
    static func replace(with reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for reminder in reminders {
            // A newer sync has taken over.
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = reminder.isSilent ? nil : .default
            content.interruptionLevel = reminder.isSilent ? .passive : .active
            let parts = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: reminder.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }
}

struct ReminderSettings: View {
    @AppStorage("reminders") private var storage = ""
    @State private var denied = false
    @AppStorage("notificationsAllowed") private var allowed = false

    var body: some View {
        let preferences = Binding(
            get: { ReminderPreferences(json: storage) }, set: { storage = $0.json })
        Form {
            Section {
                Toggle("Flight reminders", isOn: preferences.isEnabled)
            } footer: {
                Text(
                    denied
                        ? "Notifications are turned off for Paperplane in system settings."
                        : "Reminders use the times you entered. They don't know about real delays.")
            }
            if preferences.wrappedValue.isEnabled {
                Section("Remind me") {
                    Toggle("The day before", isOn: preferences.dayBefore)
                    Toggle("Around boarding", isOn: preferences.boarding)
                    Toggle("At departure", isOn: preferences.departure)
                    Toggle("At arrival", isOn: preferences.arrival)
                }
                Section("Quiet hours") {
                    Toggle("Deliver silently overnight", isOn: preferences.hasQuietHours)
                    if preferences.wrappedValue.hasQuietHours {
                        hourPicker("From", preferences.quietStart)
                        hourPicker("Until", preferences.quietEnd)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Reminders")
        .task(id: preferences.wrappedValue.isEnabled) {
            guard preferences.wrappedValue.isEnabled else { return }
            allowed = await ReminderScheduler.requestPermission()
            denied = !allowed
        }
    }

    private func hourPicker(_ title: LocalizedStringKey, _ hour: Binding<Int>) -> some View {
        Picker(title, selection: hour) {
            ForEach(0..<24, id: \.self) { value in
                Text(
                    Calendar.current.date(bySettingHour: value, minute: 0, second: 0, of: .now) ?? .now,
                    format: .dateTime.hour()
                ).tag(value)
            }
        }
    }
}
