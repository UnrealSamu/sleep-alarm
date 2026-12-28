import Foundation
import WatchKit
import WidgetKit

/// What happened on the watch, newest first, so that a missing wake can be explained.
enum Diary {
    static let key = "diary"
    private static let lock = NSLock()

    static func add(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        let old = UserDefaults.standard.string(forKey: key)?.split(separator: "\n").map(String.init) ?? []
        let day = Date.now.formatted(.dateTime.day().month(.twoDigits))
        let line = "\(day) \(time(.now))  \(text)"
        UserDefaults.standard.set(([line] + old).prefix(80).joined(separator: "\n"), forKey: key)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// The conditions that can keep watchOS from waking the app.
    @MainActor
    static func conditions() async -> String {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        let complications = await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
            WidgetCenter.shared.getCurrentConfigurations { result in
                continuation.resume(returning: (try? result.get()).map { "\($0.count)" } ?? "?")
            }
        }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled ? "sì" : "no"
        return "batteria \(Int(device.batteryLevel * 100))%\(charging ? " in carica" : ""), "
            + "risparmio energetico \(lowPower), complicazioni \(complications)"
    }
}
