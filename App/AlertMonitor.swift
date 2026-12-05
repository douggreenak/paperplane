import PaperplaneAirports
import PaperplaneCore
import SwiftUI
import UserNotifications

/// While Paperplane is open, looks in on watched aircraft and saved airports and sends notices about changes.
struct AlertMonitor: ViewModifier {
    let provider: any FlightDataProvider
    let info: any AirportInfoSource
    /// Seconds between checks.
    let interval: TimeInterval

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("alertsEnabled") private var isEnabled = false
    @AppStorage("watchlist") private var watchlist = "[]"
    @AppStorage(SavedAirports.key) private var savedAirports = ""
    @State private var watcher = AlertWatcher()

    private struct Key: Equatable {
        var isActive: Bool
        var watchlist: String
        var airports: String
    }

    private var key: Key {
        Key(isActive: isEnabled && scenePhase != .background, watchlist: watchlist, airports: savedAirports)
    }

    func body(content: Content) -> some View {
        content.task(id: key) {
            guard key.isActive else { return }
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func check() async {
        let airports = SavedAirports(storage: savedAirports).codes.compactMap {
            AirportDatabase.bundled.airport(code: $0)
        }
        var next = watcher
        let alerts = await next.check(
            aircraft: Watchlist(json: watchlist).items, airports: airports, near: NearbyPlace.load(),
            provider: provider, info: info)
        guard !Task.isCancelled else { return }
        watcher = next
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            // Delivered at once, so the reminder planner's replacing of pending requests leaves it alone.
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "alert.\(alert.id)", content: content, trigger: nil))
        }
    }
}
