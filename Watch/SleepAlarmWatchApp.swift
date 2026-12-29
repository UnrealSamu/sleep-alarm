import CoreMotion
import SwiftUI
import WatchKit
import WidgetKit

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

    /// Running for another reason must not push back a wake that is still due.
    static func scheduleIfNeeded() {
        if let next = UserDefaults.standard.object(forKey: nextKey) as? Date {
            if next > .now { return }
            Diary.add("il risveglio delle \(Diary.time(next)) non era ancora arrivato")
        }
        schedule()
    }
}

/// One complete check: read the movement, look for the onset, tell the iPhone.
enum Check {
    @discardableResult
    static func run(source: String, limit: TimeInterval) async -> NightResult {
        var night = await NightMonitor.shared.run(source: source, limit: limit)
        night.detail += " | \(await conditions())"
        Diary.add(night.detail)
        await WatchLink.shared.send(night)
        return night
    }

    /// How many of our icons are on the watch face; nil when watchOS does not tell.
    static func iconCount() async -> Int? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int?, Never>) in
            WidgetCenter.shared.getCurrentConfigurations { result in
                continuation.resume(returning: (try? result.get())?.count)
            }
        }
    }

    /// The conditions that can keep watchOS from waking the app.
    @MainActor
    private static func conditions() async -> String {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        let complications = await iconCount().map { "\($0)" } ?? "?"
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled ? "sì" : "no"
        return "risvegli watchOS \(Store.Counter.system.value), iPhone \(Store.Counter.phone.value), "
            + "icona \(Store.Counter.icon.value), "
            + "batteria \(Int(device.batteryLevel * 100))%\(charging ? " in carica" : ""), "
            + "risparmio energetico \(lowPower), complicazioni \(complications)"
    }
}

/// Receives the background wakes through the WatchKit delegate: on the first
/// night the SwiftUI `.backgroundTask` modifier never delivered one.
final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Diary.add("app avviata, watchOS \(WKInterfaceDevice.current().systemVersion)"
            + (Store.isShared ? "" : ", icona separata dall'app"))
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            // A wake delivered while the app is on screen does not prove anything.
            let inBackground = WKApplication.shared().applicationState != .active
            switch task {
            case is WKApplicationRefreshBackgroundTask:
                if inBackground { Store.Counter.system.increment() }
                Diary.add(inBackground ? "RISVEGLIO da watchOS" : "risveglio da watchOS con l'app aperta")
                // Plan the next wake first, in case this one is cut short.
                Refresh.schedule()
                check(task, source: inBackground ? "sfondo" : "app aperta")
            case is WKWatchConnectivityRefreshBackgroundTask:
                if inBackground { Store.Counter.phone.increment() }
                Diary.add(inBackground ? "RISVEGLIO dall'iPhone" : "chiamata dell'iPhone con l'app aperta")
                Refresh.scheduleIfNeeded()
                check(task, source: "iPhone")
            default:
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    private func check(_ task: WKRefreshBackgroundTask, source: String) {
        let work = Task {
            await WatchLink.shared.settle()
            if Store.defaults.double(forKey: Report.testUntil) > Date.now.timeIntervalSince1970 {
                TestAlerts.shared.post("Watch", "Mi sono SVEGLIATO (\(source)), ora rispondo all'iPhone")
            }
            await Check.run(source: source, limit: 8)
            task.setTaskCompletedWithSnapshot(false)
        }
        task.expirationHandler = {
            Diary.add("watchOS ha chiesto di fermarsi (\(source))")
            work.cancel()
        }
    }
}

@main
struct SleepAlarmWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate

    init() {
        TestAlerts.shared.activate()
        WatchLink.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchView()
        }
    }
}

struct WatchView: View {
    @State private var onset: Date?
    @State private var checking = true
    @State private var iconMissing = false
    @State private var diary = ""
    @Environment(\.scenePhase) private var scenePhase

    private var motionDenied: Bool { CMSensorRecorder.authorizationStatus() == .denied }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    status
                    NavigationLink("Dettagli") { details }
                }
            }
            .navigationTitle("Sonno Pieno")
        }
        .task { await refresh() }
        // Coming back to the app only shows what happened, without starting a check.
        .onChange(of: scenePhase) { reloadDiary() }
    }

    @ViewBuilder
    private var status: some View {
        if motionDenied {
            message("exclamationmark.triangle.fill", "Permesso mancante",
                    "Consenti Movimento e fitness nelle Impostazioni.")
        } else if iconMissing {
            message("exclamationmark.triangle.fill", "Manca l'icona",
                    "Metti Sonno Pieno sul quadrante, altrimenti la sveglia non funziona.")
        } else if checking {
            ProgressView("Controllo…")
        } else if let onset {
            message("moon.zzz.fill", Diary.time(onset), "Ti sei addormentato a quest'ora.")
        } else {
            message("moon.stars.fill", "Tutto pronto", "Puoi chiudere l'app e dormire.")
        }
    }

    private func message(_ icon: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.title2)
                .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.56))
            Text(title).font(.title3.bold())
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var details: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button("Controlla ora") { Task { await refresh() } }
                Text("Risvegli da soli").font(.footnote.bold())
                counter("watchOS", .system)
                counter("iPhone", .phone)
                counter("Icona", .icon)
                Text("Diario").font(.footnote.bold())
                Text(diary)
                    .font(.caption2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("Dettagli")
    }

    private func counter(_ name: String, _ counter: Store.Counter) -> some View {
        // Reading `diary` makes the numbers follow it.
        let _ = diary
        let last = counter.last.map { ", ultimo \(Diary.time($0))" } ?? ""
        return Text("\(name): \(counter.value)\(last)").font(.footnote)
    }

    private func reloadDiary() {
        diary = Store.defaults.string(forKey: Diary.key) ?? ""
    }

    private func refresh() async {
        Store.defaults.set(Date.now, forKey: Store.appOpenedKey)
        Refresh.scheduleIfNeeded()
        checking = true
        onset = await Check.run(source: "app aperta", limit: 120).onset
        iconMissing = await Check.iconCount() == 0
        checking = false
        // Starts the icon's own cycle of updates.
        Store.defaults.set(Date.now, forKey: Store.appOpenedKey)
        WidgetCenter.shared.reloadAllTimelines()
        reloadDiary()
        // For the test mode, which is turned on from the iPhone. Asked only once by watchOS.
        _ = await TestAlerts.shared.askPermission()
    }
}
