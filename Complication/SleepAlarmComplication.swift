import CoreMotion
import SwiftUI
import WidgetKit

/// The icon on the watch face. Its presence is what makes watchOS grant the app
/// background time, and each update of the icon also looks for the sleep onset.
struct AlarmEntry: TimelineEntry {
    let date: Date
    var recording = true
    /// The automatic alarm is on.
    var ready = true
    /// The alarm still to come, as last confirmed by the iPhone.
    var alarm: Date?
    /// The test alarm, until 15 minutes after it: the icon takes a while to change.
    var test: Date?
    var phase = MoonView.evening

    init(date: Date, recording: Bool = true) {
        self.date = date
        self.recording = recording
        ready = Store.isReady
        let test = Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.testAlarm))
        if test.addingTimeInterval(15 * 60) > date { self.test = test }
        let alarm = Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.alarm))
        let minutes = Store.defaults.integer(forKey: Report.minutes)
        guard alarm > date, minutes > 0 else { return }
        self.alarm = alarm
        phase = MoonView.phase(onset: alarm.addingTimeInterval(-Double(minutes) * 60), alarm: alarm, now: date)
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> AlarmEntry { AlarmEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (AlarmEntry) -> Void) {
        completion(AlarmEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlarmEntry>) -> Void) {
        Task {
            let recording = await IconCheck.run()
            // The moon keeps filling up between two updates, normally 20 to 45 minutes
            // apart. The last entry appears only if no other update comes in the meantime.
            let now = Date.now
            var entries = stride(from: 0.0, to: 90, by: 15).map {
                AlarmEntry(date: now.addingTimeInterval($0 * 60), recording: recording)
            }
            entries.append(AlarmEntry(date: now.addingTimeInterval(90 * 60), recording: false))
            Self.remember(entries[0])
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(20 * 60))))
        }
    }

    /// The diary tells what the icon was asked to show: if the watch face says something
    /// else, watchOS did not draw it.
    private static func remember(_ entry: AlarmEntry) {
        let key = "iconSentence"
        Store.defaults.set(entry.alarm?.timeIntervalSince1970 ?? 0, forKey: Store.iconAlarmKey)
        guard Store.defaults.string(forKey: key) != entry.sentence else { return }
        Store.defaults.set(entry.sentence, forKey: key)
        Diary.add("sul quadrante ora: \(entry.sentence)")
    }
}

extension AlarmEntry {
    var sentence: String {
        guard recording else { return "Apri Sonno Pieno" }
        if let alarm { return "Sveglia \(Diary.time(alarm))" }
        if let test { return "Prova \(Diary.time(test))" }
        return ready ? "Sonno attivo" : "Sveglia spenta"
    }

    var short: String {
        guard recording else { return "apri" }
        return (alarm ?? test).map(Diary.time) ?? (ready ? "attivo" : "spenta")
    }
}

enum IconCheck {
    private static let busyKey = "iconBusy"

    /// Returns whether the movement is being recorded.
    static func run() async -> Bool {
        // Updates that follow an opening of the app prove nothing.
        let opened = Store.defaults.object(forKey: Store.appOpenedKey) as? Date ?? .distantPast
        if Date.now.timeIntervalSince(opened) > 120 { Store.Counter.icon.increment() }

        let status = CMSensorRecorder.authorizationStatus()
        guard status == .authorized else {
            Diary.add("icona aggiornata, ma senza permesso movimento (\(status.rawValue))")
            return false
        }
        // If watchOS stopped the previous check half way, skip one turn.
        guard !Store.defaults.bool(forKey: busyKey) else {
            Store.defaults.set(false, forKey: busyKey)
            Diary.add("icona aggiornata, ma il controllo precedente si era interrotto")
            return true
        }
        Store.defaults.set(true, forKey: busyKey)
        let night = await NightMonitor.shared.run(source: "icona", limit: 5)
        Diary.add(night.detail)
        Store.defaults.set(false, forKey: busyKey)
        return true
    }
}

/// The moon and the time of the alarm; "attivo" while there is no alarm yet, and a
/// warning when the movement is not being recorded.
struct AlarmIcon: View {
    @Environment(\.widgetFamily) private var family
    let entry: AlarmEntry

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(entry.sentence, systemImage: entry.recording ? "moon.zzz.fill" : "exclamationmark.triangle.fill")
        case .accessoryCorner:
            picture.padding(4).widgetLabel(entry.sentence)
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    picture.frame(width: 20, height: 20)
                    Text(entry.short)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.sentence)
        }
    }

    @ViewBuilder
    private var picture: some View {
        if entry.recording {
            MoonView(phase: entry.phase, dark: .white.opacity(0.25))
        } else {
            Image(systemName: "exclamationmark.triangle.fill")
        }
    }
}

@main
struct SleepAlarmComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepAlarm", provider: Provider()) { entry in
            AlarmIcon(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Sonno Pieno")
        .description("L'ora della sveglia, e se il movimento viene registrato.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
