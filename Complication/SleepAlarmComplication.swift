import CoreMotion
import SwiftUI
import WidgetKit

/// The icon on the watch face. Its presence is what makes watchOS grant the app
/// background time, and each update of the icon also looks for the sleep onset.
struct AlarmEntry: TimelineEntry {
    let date: Date
    var recording = true
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> AlarmEntry { AlarmEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (AlarmEntry) -> Void) {
        completion(AlarmEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlarmEntry>) -> Void) {
        Task {
            let recording = await IconCheck.run()
            // The second entry appears by itself only if no other update comes in the
            // meantime (they are normally 20 to 45 minutes apart).
            let entries = [
                AlarmEntry(date: .now, recording: recording),
                AlarmEntry(date: .now.addingTimeInterval(90 * 60), recording: false),
            ]
            completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(20 * 60))))
        }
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

/// Says at a glance whether the movement is being recorded.
struct AlarmIcon: View {
    @Environment(\.widgetFamily) private var family
    let recording: Bool

    private var symbol: String { recording ? "moon.zzz.fill" : "exclamationmark.triangle.fill" }
    private var text: String { recording ? "attivo" : "apri" }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(recording ? "Sonno attivo" : "Apri Sonno Pieno", systemImage: symbol)
        case .accessoryCorner:
            Image(systemName: symbol).font(.title2).widgetLabel(text)
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol)
                    Text(text).font(.system(size: 11, weight: .medium)).minimumScaleFactor(0.6)
                }
            }
        }
    }
}

@main
struct SleepAlarmComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepAlarm", provider: Provider()) { entry in
            AlarmIcon(recording: entry.recording)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Sonno Pieno")
        .description("Tiene attivo il rilevamento notturno.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
