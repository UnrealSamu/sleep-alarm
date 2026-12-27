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

@main
struct SleepAlarmWatchApp: App {
    init() {
        WatchLink.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchView()
        }
        .backgroundTask(.appRefresh(Refresh.identifier)) {
            // Plan the next wake first, in case this one is cut short.
            await MainActor.run { Refresh.schedule() }
            await NightMonitor.shared.run(source: "sfondo")
        }
    }
}

struct WatchView: View {
    @State private var status = "Avvio…"

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(status).font(.footnote)
                Button("Controlla ora") { Task { await refresh() } }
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
