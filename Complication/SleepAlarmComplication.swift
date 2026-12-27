import SwiftUI
import WidgetKit

/// A static icon. Its presence on the active watch face is what makes
/// watchOS grant the app background refreshes.
struct AlarmEntry: TimelineEntry {
    let date: Date
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> AlarmEntry { AlarmEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (AlarmEntry) -> Void) {
        completion(AlarmEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlarmEntry>) -> Void) {
        completion(Timeline(entries: [AlarmEntry(date: .now)], policy: .never))
    }
}

@main
struct SleepAlarmComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepAlarm", provider: Provider()) { _ in
            Image(systemName: "alarm")
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Sleep Alarm")
        .description("Tiene attivo il rilevamento notturno.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
