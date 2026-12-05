import UserNotifications

/// Shows notifications that arrive while Paperplane is open. Without a delegate the system drops them, which would lose
/// every emergency notice, since those are only found while the map is on screen.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Reminders held back by quiet hours go to the list without interrupting.
        notification.request.content.interruptionLevel == .passive ? [.list] : [.banner, .list, .sound]
    }
}
