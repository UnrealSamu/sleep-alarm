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
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    struct Fact: Identifiable {
        let name: String
        let value: String
        var id: String { name }
    }

    private(set) var points: [Point] = []
    private(set) var facts: [Fact] = []
    private(set) var slots: [Fact] = []
    private(set) var onset: Date?
    private(set) var problem: String?

    var report: String {
        guard enabled else { return "" }
        let lines = problem.map { [$0] } ?? (facts + slots).map { "\($0.name): \($0.value)" }
        return "\n\nBATTITO (solo raccolta)\n" + lines.joined(separator: "\n")
    }

    /// From 3 hours before the onset to the alarm.
    func refresh(onset: Date?, alarm: Date?) async {
        guard enabled else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            problem = "Salute non è disponibile su questo iPhone"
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
            describe(beats, stages: stages, onset: onset)
        } catch {
            problem = "Errore nella lettura di Salute: \(error.localizedDescription)"
        }
    }

    private func describe(_ beats: [HKQuantitySample], stages: [HKCategorySample], onset: Date?) {
        let unit = HKUnit.count().unitDivided(by: .minute())
        self.onset = onset
        points = beats.enumerated().map { index, beat in
            Point(id: index, date: beat.startDate, value: beat.quantity.doubleValue(for: unit))
        }
        problem = points.isEmpty
            ? "Nessuna misura. Controlla il permesso in Salute, oppure il Watch non ha misurato." : nil

        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map { $0.rawValue })
        let apple = stages.first { asleep.contains($0.value) }
        let gaps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        facts = [
            Fact(name: "Addormentato (app)", value: onset.map { time($0) } ?? "-"),
            Fact(name: "Addormentato (Apple)", value: apple.map { time($0.startDate) } ?? "-"),
            Fact(name: "Misure", value: "\(points.count)"),
            Fact(name: "Pausa più lunga", value: "\(Int((gaps.max() ?? 0) / 60)) min"),
        ]
        if let onset {
            let before = points.filter { $0.date < onset && $0.date >= onset.addingTimeInterval(-3600) }
            let after = points.filter { $0.date >= onset && $0.date < onset.addingTimeInterval(3600) }
            facts.append(Fact(name: "Media nell'ora prima", value: average(before)))
            facts.append(Fact(name: "Media nell'ora dopo", value: average(after)))
        }

        let groups = Dictionary(grouping: points) { Int($0.date.timeIntervalSince1970 / 300) }
        slots = groups.keys.sorted().map { key in
            let group = groups[key] ?? []
            let date = Date(timeIntervalSince1970: Double(key) * 300)
            return Fact(name: time(date), value: "\(average(group)) (\(group.count) mis.)")
        }
    }

    private func average(_ points: [Point]) -> String {
        guard !points.isEmpty else { return "-" }
        let sum = points.reduce(0) { $0 + $1.value }
        return "\(Int((sum / Double(points.count)).rounded()))"
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
