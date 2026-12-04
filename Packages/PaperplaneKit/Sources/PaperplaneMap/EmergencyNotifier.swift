import PaperplaneCore
import UserNotifications

enum EmergencyNotifier {
    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func announce(_ state: AircraftState) async {
        guard let emergency = state.emergency else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(state.callsign ?? state.aircraft.registration ?? state.id.value.uppercased()) is squawking"
        content.body = "\(emergency.title). This is sometimes set by mistake."
        content.sound = .default
        // Not part of the flight reminders, which are replaced as a set.
        let request = UNNotificationRequest(identifier: "emergency.\(state.id.value)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
