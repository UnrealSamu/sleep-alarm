import SwiftUI
import WatchConnectivity

/// Everything that must live as long as the process, whether it was started by
/// the user, by a report from the Watch or by a Shortcuts automation.
@MainActor
final class AppCore {
    static let shared = AppCore()

    let service: AlarmService
    let pulse: PhonePulse
    private let link: PhoneLink

    private init() {
        TestAlerts.shared.activate()
        service = AlarmService()
        link = PhoneLink(service: service)
        pulse = PhonePulse(service: service)
        // Only the latest status matters, so it replaces one not delivered yet.
        service.statusChanged = { [service] in
            try? WCSession.default.updateApplicationContext(PhoneLink.status(of: service))
        }
    }
}

@main
struct SleepAlarmApp: App {
    /// Created at launch so a background wake from the Watch is received.
    private let service = AppCore.shared.service

    var body: some Scene {
        WindowGroup {
            ContentView(service: service)
        }
    }
}
