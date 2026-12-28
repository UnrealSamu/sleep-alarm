import SwiftUI

@main
struct SleepAlarmApp: App {
    @State private var service: AlarmService
    private let link: PhoneLink
    private let pulse: PhonePulse

    init() {
        let service = AlarmService()
        _service = State(initialValue: service)
        // Activated at launch so a background wake from the Watch is received.
        link = PhoneLink(service: service)
        pulse = PhonePulse(service: service)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(service: service)
        }
    }
}
