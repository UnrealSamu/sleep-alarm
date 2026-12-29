import UserNotifications

/// Notifications of the test mode: they show every step while it happens.
final class TestAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TestAlerts()

    /// Needed to see the notifications also while the app is on screen.
    func activate() {
        UNUserNotificationCenter.current().delegate = self
    }

    func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func post(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
