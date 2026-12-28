import SwiftUI
import WatchKit

enum Refresh {
    static let identifier = "night"
    static let nextKey = "nextWake"

    /// watchOS decides when (and whether) to actually run this.
    static func schedule() {
        let date = Date.now.addingTimeInterval(15 * 60)
        UserDefaults.standard.set(date, forKey: nextKey)
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: date,
            userInfo: identifier as NSString
        ) { error in
            if let error {
                UserDefaults.standard.removeObject(forKey: nextKey)
                Diary.add("ERRORE richiesta risveglio: \(error.localizedDescription)")
            } else {
                Diary.add("risveglio chiesto per le \(Diary.time(date))")
            }
        }
    }

    /// Opening the app must not push back a wake that is still due.
    static func scheduleIfNeeded() {
        if let next = UserDefaults.standard.object(forKey: nextKey) as? Date {
            if next > .now { return }
            Diary.add("il risveglio delle \(Diary.time(next)) non era ancora arrivato")
        }
        schedule()
    }
}

/// Receives the background wakes through the WatchKit delegate: on the first
/// night the SwiftUI `.backgroundTask` modifier never delivered one.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    static let wakeCountKey = "wakeCount"
    static let lastWakeKey = "lastWake"

    func applicationDidFinishLaunching() {
        Diary.add("app avviata, watchOS \(WKInterfaceDevice.current().systemVersion)")
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard task is WKApplicationRefreshBackgroundTask else {
                Diary.add("altra attività di sistema: \(type(of: task))")
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            // A wake delivered while the app is on screen does not prove anything.
            let inBackground = WKApplication.shared().applicationState != .active
            if inBackground {
                // Counted on the watch, so a wake is visible even if the report is lost.
                let defaults = UserDefaults.standard
                defaults.set(defaults.integer(forKey: Self.wakeCountKey) + 1, forKey: Self.wakeCountKey)
                defaults.set(Date.now, forKey: Self.lastWakeKey)
            }
            Diary.add(inBackground ? "RISVEGLIO ricevuto" : "risveglio ricevuto con l'app aperta")
            // Plan the next wake first, in case this one is cut short.
            Refresh.schedule()
            Task {
                await NightMonitor.shared.run(source: inBackground ? "sfondo" : "app aperta")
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
    @AppStorage(Diary.key) private var diary = ""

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
                Text("Diario").font(.footnote.bold())
                Text(diary)
                    .font(.caption2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        Refresh.scheduleIfNeeded()
        status = await NightMonitor.shared.run(source: "app aperta")
    }
}
