import HealthKit
import Observation

/// Only collects data, to find out whether the heart rate would help. Reads what the
/// Watch already saved in Health, and only while the details page is open: the alarm
/// never uses it and nothing here runs at night.
@MainActor
@Observable
final class HeartLog {
    private static let key = "heartLog"
    private let store = HKHealthStore()
    private let heartRate = HKQuantityType(.heartRate)
    private let sleep = HKCategoryType(.sleepAnalysis)

    var enabled = UserDefaults.standard.bool(forKey: HeartLog.key) {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    private(set) var lines: [String] = []

    var report: String {
        enabled ? "\n\nBATTITO (solo raccolta)\n" + lines.joined(separator: "\n") : ""
    }

    /// From 3 hours before the onset to the alarm.
    func refresh(onset: Date?, alarm: Date?) async {
        guard enabled else {
            lines = []
            return
        }
        guard HKHealthStore.isHealthDataAvailable() else {
            lines = ["Salute non è disponibile su questo iPhone"]
            return
        }
        let start = (onset ?? .now.addingTimeInterval(-9 * 3600)).addingTimeInterval(-3 * 3600)
        var end = Date.now
        if let onset, let alarm, alarm > onset { end = min(end, alarm) }
        do {
            // iOS shows the request only the first time.
            try await store.requestAuthorization(toShare: [], read: [heartRate, sleep])
            let window = HKQuery.predicateForSamples(withStart: start, end: end)
            let beats = try await HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: heartRate, predicate: window)],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
            let stages = try await HKSampleQueryDescriptor(
                predicates: [.categorySample(type: sleep, predicate: window)],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
            lines = describe(beats, stages: stages, onset: onset)
        } catch {
            lines = ["ERRORE lettura di Salute: \(error.localizedDescription)"]
        }
    }

    private func describe(_ beats: [HKQuantitySample], stages: [HKCategorySample], onset: Date?) -> [String] {
        let unit = HKUnit.count().unitDivided(by: .minute())
        let points = beats.map { (date: $0.startDate, value: $0.quantity.doubleValue(for: unit)) }
        guard !points.isEmpty else {
            return ["nessun dato: controlla il permesso in Salute, oppure il Watch non ha misurato"]
        }
        var result: [String] = []

        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let apple = stages.first { asleep.contains($0.value) }?.startDate
        result.append("addormentato secondo noi: \(onset.map { time($0) } ?? "?"), secondo Apple: \(apple.map { time($0) } ?? "?")")

        let gaps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        result.append("\(points.count) misure, pausa più lunga \(Int((gaps.max() ?? 0) / 60)) min")

        if let onset {
            let before = points.filter { $0.date < onset && $0.date >= onset.addingTimeInterval(-3600) }
            let after = points.filter { $0.date >= onset && $0.date < onset.addingTimeInterval(3600) }
            result.append("media nell'ora prima: \(average(before.map { $0.value })), nell'ora dopo: \(average(after.map { $0.value }))")
        }

        // One line every 5 minutes.
        let slots = Dictionary(grouping: points) { Int($0.date.timeIntervalSince1970 / 300) }
        for slot in slots.keys.sorted() {
            let values = slots[slot, default: []].map { $0.value }
            let date = Date(timeIntervalSince1970: Double(slot) * 300)
            result.append("\(time(date))  \(average(values))  (\(values.count) mis.)")
        }
        return result
    }

    private func average(_ values: [Double]) -> String {
        values.isEmpty ? "-" : "\(Int((values.reduce(0, +) / Double(values.count)).rounded()))"
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
