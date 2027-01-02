import CoreMotion
import SleepCore
import SwiftUI
import WatchKit
import WidgetKit

enum Refresh {
    static let nextKey = "nextWake"

    /// Shorter after the alarm, until the summary of the night has been sent.
    /// Shorter still while steps can keep the alarm from ringing again.
    private static var interval: TimeInterval {
        if WatchLink.stoppedAt != nil { return 2 * 60 }
        return Morning.isWaiting(now: .now) ? 5 * 60 : 15 * 60
    }

    /// watchOS decides when (and whether) to actually run this.
    static func schedule() {
        let date = Date.now.addingTimeInterval(interval)
        UserDefaults.standard.set(date, forKey: nextKey)
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: date,
            userInfo: nil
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
            if next > .now {
                // The alarm has just been stopped: the wake asked before it is too far away.
                if next.timeIntervalSinceNow > interval + 60 { schedule() }
                return
            }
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
        let icons = await iconCount()
        if icons == 0, night.problem == nil {
            night.problem = "Sul quadrante del Watch manca l'icona di Sonno Pieno: senza, la sveglia non funziona."
        }
        night.detail += " | \(await conditions(icons: icons))"
        Diary.add(night.detail)
        await WatchLink.shared.send(night)
        return night
    }

    /// The movements for the picture on the iPhone. Always after the report: the alarm
    /// must never wait for them.
    static func sendMoves(of night: NightResult) async {
        guard let onset = night.onset, !Task.isCancelled else { return }
        let alarm = Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.alarm))
        let end = alarm > onset ? alarm : onset.addingTimeInterval(12 * 3600)
        let epochs = await NightMonitor.shared.sleep(from: onset, to: end, limit: 4)
        guard let last = epochs.last, !Task.isCancelled else { return }
        let finder = MoveFinder()
        let walks = await Steps.walks(among: finder.activeStretches(in: epochs))
        let moves = finder.moves(in: epochs, walks: walks)
        WatchLink.shared.send(NightMoves(onset: onset, upTo: last.start, moves: Array(moves.suffix(200))))
        func count(_ kind: NightMove.Kind) -> Int { moves.filter { $0.kind == kind }.count }
        Diary.add("movimenti fino alle \(Diary.time(last.start)): girato \(count(.turn)), "
            + "braccio alzato \(count(.lift)), in piedi \(count(.up))")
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
    private static func conditions(icons: Int?) -> String {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        let complications = icons.map { "\($0)" } ?? "?"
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
        // By day a wake from watchOS has nothing new to say to the iPhone.
        let idle = source == "sfondo" && WatchLink.stoppedAt == nil
            && (10..<20).contains(Calendar.current.component(.hour, from: .now))
        let work = Task {
            if idle {
                // Keeps the recording going; the wearer may also have just got up.
                let night = await NightMonitor.shared.run(source: source, limit: 8)
                await Morning.shared.check(night)
                return task.setTaskCompletedWithSnapshot(false)
            }
            await WatchLink.shared.settle()
            // Only now it is known whether the alarm has just been stopped.
            if WatchLink.stoppedAt != nil { await MainActor.run { Refresh.scheduleIfNeeded() } }
            if Store.defaults.double(forKey: Report.testUntil) > Date.now.timeIntervalSince1970 {
                TestAlerts.shared.post("Watch", "Mi sono SVEGLIATO (\(source)), ora rispondo all'iPhone")
            }
            let night = await Check.run(source: source, limit: 8)
            await Morning.shared.check(night)
            if source == "iPhone" { await Check.sendMoves(of: night) }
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
    @State private var summary = Morning.saved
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
        } else if let summary, Morning.isCurrent(summary, now: .now) {
            SummaryView(summary: summary, alarm: alarm)
        } else if checking && alarm <= .now {
            ProgressView("Controllo…")
        } else {
            TimelineView(.everyMinute) { context in
                VStack(spacing: 6) { night(now: context.date) }
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// Comes from the iPhone with its latest confirmation.
    private var alarm: Date { Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.alarm)) }

    @ViewBuilder
    private func night(now: Date) -> some View {
        let minutes = Store.defaults.integer(forKey: Report.minutes)
        if alarm > now {
            let onset = alarm.addingTimeInterval(-Double(minutes) * 60)
            MoonView(phase: MoonView.phase(onset: onset, alarm: alarm, now: now)).frame(width: 64)
            Text(Diary.time(alarm))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(Color.moon)
            Text("Sveglia tra \(sleepText(minutes: minutesLeft(until: alarm, from: now)))").font(.footnote)
            Text("Sonno iniziato alle \(Diary.time(onset))").font(.footnote).foregroundStyle(.secondary)
        } else if !Store.isReady {
            scene(0, "Sveglia spenta")
            Text("Controlla l'app sull'iPhone.").font(.footnote).foregroundStyle(.secondary)
        } else if let onset, alarm < onset {
            scene(MoonView.evening, "In attesa")
            Text("Sonno iniziato alle \(Diary.time(onset)). Sveglia non ancora confermata.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if onset != nil, now.timeIntervalSince(alarm) < 4 * 3600 {
            scene(1, "Buongiorno")
        } else {
            scene(MoonView.evening, minutes > 0 ? "\(sleepText(minutes: minutes)) di sonno" : "Tutto pronto")
            Text("Puoi chiudere l'app e dormire.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func scene(_ phase: Double, _ title: String) -> some View {
        VStack(spacing: 6) {
            MoonView(phase: phase).frame(width: 64)
            Text(title)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func message(_ icon: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.title2)
                .foregroundStyle(Color.moon)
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
        summary = Morning.saved
    }

    private func refresh() async {
        Store.defaults.set(Date.now, forKey: Store.appOpenedKey)
        Refresh.scheduleIfNeeded()
        checking = true
        let night = await Check.run(source: "app aperta", limit: 120)
        onset = night.onset
        await Morning.shared.check(night)
        summary = Morning.saved
        iconMissing = await Check.iconCount() == 0
        checking = false
        // Starts the icon's own cycle of updates.
        Store.defaults.set(Date.now, forKey: Store.appOpenedKey)
        WidgetCenter.shared.reloadAllTimelines()
        reloadDiary()
        // For the summary of the night and the test mode. Asked only once by watchOS.
        _ = await TestAlerts.shared.askPermission()
        await Check.sendMoves(of: night)
    }
}
