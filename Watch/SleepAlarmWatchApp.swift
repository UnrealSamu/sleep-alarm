import SwiftUI
import WatchKit

enum Refresh {
    static let identifier = "night"

    /// watchOS decides when (and whether) to actually run this.
    static func schedule() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: .now.addingTimeInterval(15 * 60),
            userInfo: identifier as NSString
        ) { error in
            if let error { print("refresh non pianificato: \(error)") }
        }
    }
}

/// Receives the background wakes through the WatchKit delegate: on the first
/// night the SwiftUI `.backgroundTask` modifier never delivered one.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    static let wakeCountKey = "wakeCount"
    static let lastWakeKey = "lastWake"

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard task is WKApplicationRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            // Counted on the watch, so a wake is visible even if the report is lost.
            let defaults = UserDefaults.standard
            defaults.set(defaults.integer(forKey: Self.wakeCountKey) + 1, forKey: Self.wakeCountKey)
            defaults.set(Date.now, forKey: Self.lastWakeKey)
            // Plan the next wake first, in case this one is cut short.
            Refresh.schedule()
            Task {
                await NightMonitor.shared.run(source: "sfondo")
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

@main
struct SleepAlarmWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate

    init() {
        WatchLink.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchView()
        }
    }
}

struct WatchView: View {
    @State private var status = "Avvio…"
    @AppStorage(WatchDelegate.wakeCountKey) private var wakeCount = 0

    private var wakeSummary: String {
        let last = UserDefaults.standard.object(forKey: WatchDelegate.lastWakeKey) as? Date
        let time = last.map { ", ultimo \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        return "Risvegli automatici: \(wakeCount)\(time)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(status).font(.footnote)
                Button("Controlla ora") { Task { await refresh() } }
                Text(wakeSummary).font(.footnote)
                Text("Metti la complicazione Sleep Alarm sul quadrante.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        Refresh.schedule()
        status = await NightMonitor.shared.run(source: "app aperta")
    }
}
