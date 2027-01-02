import Foundation
import SleepCore
import SwiftUI
import UserNotifications
import WatchKit

/// Notices that the wearer got up and sends the summary of the night, once per night.
/// The alarm never depends on it: it always runs after the report to the iPhone.
actor Morning {
    static let shared = Morning()

    private static let key = "summary"
    /// Later than this it is no longer news.
    private static let fresh: TimeInterval = 4 * 3600
    private let planner = AlarmPlanner()

    static var saved: NightSummary? {
        Store.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(NightSummary.self, from: $0) }
    }

    /// Shown until 20:00, when the next night begins.
    static func isCurrent(_ summary: NightSummary, now: Date) -> Bool {
        AlarmPlanner().windowStart(now: now) <= summary.end
    }

    private static var alarm: Date { Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.alarm)) }

    /// The alarm rang less than an hour ago and its night has no summary yet.
    static func isWaiting(now: Date) -> Bool {
        let since = now.timeIntervalSince(alarm)
        guard since >= 0, since < 3600 else { return false }
        guard let saved else { return true }
        return alarm.timeIntervalSince(saved.onset) > 20 * 3600
    }

    private func isDone(_ onset: Date) -> Bool {
        Self.saved.map { planner.nightKey(for: $0.onset) == planner.nightKey(for: onset) } ?? false
    }

    func check(_ night: NightResult) async {
        guard let onset = night.onset, !isDone(onset), !Task.isCancelled else { return }
        let now = Date.now
        let alarm = Self.alarm
        // An alarm of another night, or none at all, says nothing about this one.
        let hasAlarm = alarm > onset && alarm.timeIntervalSince(onset) < 20 * 3600
        let end: Date
        let epochs: [Epoch]
        if hasAlarm && alarm <= now {
            guard now.timeIntervalSince(alarm) < Self.fresh, (await Steps.count(from: alarm, to: now) ?? 0) >= 20 else { return }
            end = alarm
            epochs = await NightMonitor.shared.sleep(from: onset, to: alarm, limit: 4)
        } else {
            guard now.timeIntervalSince(onset) < 16 * 3600 else { return }
            epochs = await NightMonitor.shared.sleep(from: onset, to: now, limit: 4)
            let finder = RiseFinder()
            guard let period = finder.activePeriod(in: epochs, onset: onset),
                  let rise = finder.rise(walks: await Steps.walks(among: finder.pieces(of: period))),
                  now.timeIntervalSince(rise) < Self.fresh else { return }
            end = rise
        }
        let summary: NightSummary
        if let last = epochs.last, end.timeIntervalSince(last.start) < 10 * 60 {
            let stretches = MoveFinder().activeStretches(in: epochs.filter { $0.start < end })
            summary = NightSummary(onset: onset, end: end, epochs: epochs, walks: await Steps.walks(among: stretches))
        } else {
            // The rest of the night is read at the next wake, but not waited for all morning.
            guard now.timeIntervalSince(end) > 45 * 60 else { return }
            summary = NightSummary(onset: onset, end: end)
        }
        // Another check may have finished in the meantime.
        guard !Task.isCancelled, !isDone(onset), let data = try? JSONEncoder().encode(summary) else { return }
        Store.defaults.set(data, forKey: Self.key)
        Diary.add("RESOCONTO: sonno \(Diary.time(onset))-\(Diary.time(end)), "
            + (hasAlarm && alarm <= now ? "in piedi dopo la sveglia" : "in piedi senza sveglia"))
        // With the app open the summary is already on screen.
        guard await WKApplication.shared().applicationState != .active else { return }
        await notify(summary, alarm: hasAlarm && alarm > now ? alarm : nil)
    }

    private func notify(_ summary: NightSummary, alarm: Date?) async {
        let content = UNMutableNotificationContent()
        content.title = "Buongiorno"
        content.body = summary.text(alarm: alarm)
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus != .authorized {
            Diary.add("resoconto non mostrato: notifiche non permesse")
        }
        do {
            try await center.add(UNNotificationRequest(identifier: Self.key, content: content, trigger: nil))
        } catch {
            Diary.add("ERRORE notifica del resoconto: \(error.localizedDescription)")
        }
    }
}

extension NightSummary {
    func text(alarm: Date?) -> String {
        var lines = ["Hai dormito circa \(sleepText(minutes: minutes)), dalle \(Diary.time(onset)) alle \(Diary.time(end))."]
        if let ups = details?.ups.count {
            lines.append(ups == 0 ? "Non ti sei mai alzato."
                : "Ti sei alzato \(ups == 1 ? "1 volta" : "\(ups) volte") nella notte.")
        }
        if let alarm { lines.append("La sveglia delle \(Diary.time(alarm)) suona lo stesso.") }
        return lines.joined(separator: "\n\n")
    }
}

struct SummaryView: View {
    let summary: NightSummary
    let alarm: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hai dormito circa").font(.footnote).foregroundStyle(.secondary)
            Text(sleepText(minutes: summary.minutes))
                .font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(Color.moon)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(Diary.time(summary.onset)) – \(Diary.time(summary.end))")
                .font(.footnote).foregroundStyle(.secondary)
            if let details = summary.details {
                row("In piedi", ups(details.ups))
                row("Girato", details.turns == 1 ? "circa 1 volta" : "circa \(details.turns) volte")
                row("Più a lungo fermo", sleepText(minutes: Int(details.longestStill / 60)))
            }
            if alarm > .now { row("Sveglia", "alle \(Diary.time(alarm))") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ups(_ dates: [Date]) -> String {
        switch dates.count {
        case 0: "mai"
        case 1: "alle \(Diary.time(dates[0]))"
        default: "\(dates.count) volte"
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Divider()
            HStack {
                Text(name)
                Spacer()
                Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing)
            }
            .font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }
}
