import CoreMotion
import SwiftUI
import WidgetKit

/// The icon on the watch face. Its presence is what makes watchOS grant the app
/// background time, and each update of the icon also looks for the sleep onset.
struct AlarmEntry: TimelineEntry {
    let date: Date
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> AlarmEntry { AlarmEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (AlarmEntry) -> Void) {
        completion(AlarmEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlarmEntry>) -> Void) {
        Task {
            await IconCheck.run()
            completion(Timeline(entries: [AlarmEntry(date: .now)], policy: .after(.now.addingTimeInterval(20 * 60))))
        }
    }
}

enum IconCheck {
    private static let busyKey = "iconBusy"

    static func run() async {
        // Updates that follow an opening of the app prove nothing.
        let opened = Store.defaults.object(forKey: Store.appOpenedKey) as? Date ?? .distantPast
        if Date.now.timeIntervalSince(opened) > 120 { Store.Counter.icon.increment() }

        let status = CMSensorRecorder.authorizationStatus()
        guard status == .authorized else {
            Diary.add("icona aggiornata, ma senza permesso movimento (\(status.rawValue))")
            return
        }
        // If watchOS stopped the previous check half way, skip one turn.
        guard !Store.defaults.bool(forKey: busyKey) else {
            Store.defaults.set(false, forKey: busyKey)
            Diary.add("icona aggiornata, ma il controllo precedente si era interrotto")
            return
        }
        Store.defaults.set(true, forKey: busyKey)
        let night = await NightMonitor.shared.run(source: "icona", limit: 5)
        Diary.add(night.detail)
        if night.onset != nil {
            WatchLink.shared.activate()
            await WatchLink.shared.send(night)
        }
        Store.defaults.set(false, forKey: busyKey)
    }
}

/// Shows the time of the last update, so a stalled icon can be seen at a glance.
struct AlarmIcon: View {
    @Environment(\.widgetFamily) private var family
    let entry: AlarmEntry

    var body: some View {
        switch family {
        case .accessoryInline:
            Label { Text(entry.date, style: .time) } icon: { Image(systemName: "alarm") }
        case .accessoryCorner:
            Image(systemName: "alarm").widgetLabel { Text(entry.date, style: .time) }
        default:
            VStack(spacing: 0) {
                Image(systemName: "alarm")
                Text(entry.date, style: .time).font(.system(size: 11)).minimumScaleFactor(0.6)
            }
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
        .configurationDisplayName("Sleep Alarm")
        .description("Tiene attivo il rilevamento notturno.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
