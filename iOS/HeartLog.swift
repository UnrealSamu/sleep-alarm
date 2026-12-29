import HealthKit
import Observation
import SleepCore

/// Only collects data, to find out whether the heart rate would help. Reads what the
/// Watch already saved in Health, and only while the details page is open: the alarm
/// never uses it. The test that runs at night is in HeartWakes.
@MainActor
@Observable
final class HeartLog {
    private static let key = "heartLog"
    private static let nightsKey = "heartNights"
    private let store = HKHealthStore()
    private let heartRate = HKQuantityType(.heartRate)
    private let sleep = HKCategoryType(.sleepAnalysis)

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: key) }
    var enabled = HeartLog.isEnabled {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    /// Newest first.
    private(set) var nights: [HeartNight] = HeartLog.savedNights() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(nights), forKey: Self.nightsKey) }
    }
    private static func savedNights() -> [HeartNight] {
        guard let data = UserDefaults.standard.data(forKey: nightsKey) else { return [] }
        return (try? JSONDecoder().decode([HeartNight].self, from: data)) ?? []
    }
    /// The night on screen, once it is over.
    private(set) var current: String?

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
        var lines: [String] = (facts + slots).map { "\($0.name): \($0.value)" }
        if let problem { lines = [problem] }
        let history = nights.map { "\($0.id): \(comparison($0)). \(verdict($0))" }
        var all = ["", "", "BATTITO, NOTTI A CONFRONTO", conclusion]
        all += history
        all += ["", "BATTITO, ULTIMA NOTTE"]
        all += lines
        return all.joined(separator: "\n")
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
            if let onset, let alarm, alarm > onset, alarm <= .now { save(onset: onset, stages: stages) }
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

        let apple = appleOnset(stages)
        let gaps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        facts = [
            Fact(name: "Addormentato (app)", value: onset.map { time($0) } ?? "-"),
            Fact(name: "Addormentato (Apple)", value: apple.map { time($0) } ?? "-"),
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

    private func appleOnset(_ stages: [HKCategorySample]) -> Date? {
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map { $0.rawValue })
        return stages.first { asleep.contains($0.value) }?.startDate
    }

    // MARK: - Would the heart rate have helped?

    private func save(onset: Date, stages: [HKCategorySample]) {
        // Later in the night the heart rate has other drops, not related to the onset.
        let samples = points
            .filter { $0.date < onset.addingTimeInterval(4 * 3600) }
            .map { HeartSample(date: $0.date, value: $0.value) }
        let gaps = zip(samples, samples.dropFirst()).map { $1.date.timeIntervalSince($0.date) }
        // Named after the evening, also when falling asleep past midnight.
        let id = onset.addingTimeInterval(-12 * 3600).formatted(.iso8601.year().month().day())
        let night = HeartNight(
            id: id, movement: onset, heart: HeartAnalysis.onset(in: samples), apple: appleOnset(stages),
            samples: samples.count, longestGap: gaps.max() ?? 0)
        var updated = nights.filter { $0.id != id }
        updated.append(night)
        updated.sort { $0.id > $1.id }
        nights = Array(updated.prefix(60))
        current = id
    }

    func comparison(_ night: HeartNight) -> String {
        func part(_ name: String, _ date: Date?, _ error: Int?) -> String {
            guard let date else { return "\(name) -" }
            guard let error else { return "\(name) \(time(date))" }
            let sign = error > 0 ? "+" : ""
            return "\(name) \(time(date)) (\(sign)\(error) min)"
        }
        return [
            part("movimento", night.movement, night.movementError),
            part("battito", night.heart, night.heartError),
            part("Apple", night.apple, nil),
        ].joined(separator: ", ")
    }

    func verdict(_ night: HeartNight) -> String {
        switch night.verdict {
        case .fewData: "Misure insufficienti"
        case .noReference: "Manca l'orario di Apple"
        case .notNeeded: "Il movimento bastava"
        case .helps: "Il battito avrebbe aiutato"
        case .noHelp: "Il battito non avrebbe aiutato"
        }
    }

    var conclusion: String {
        let valid = nights.filter { $0.verdict != .fewData && $0.verdict != .noReference }
        let helped = valid.filter { $0.verdict == .helps }.count
        let count = "Avrebbe aiutato in \(helped) su \(valid.count) notti valide."
        if valid.count < 5 { return count + " Ne servono almeno 5 per un giudizio." }
        if helped * 3 >= valid.count { return count + " Vale la pena aggiungerlo." }
        return count + " Per ora non serve."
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
