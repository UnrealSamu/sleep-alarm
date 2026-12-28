import CoreMotion
import Foundation
import SleepCore

extension CMSensorDataList: @retroactive Sequence {
    public func makeIterator() -> NSFastEnumerationIterator {
        NSFastEnumerationIterator(self)
    }
}

/// Keeps the accelerometer recording, turns it into one value per minute
/// and looks for the moment the wearer fell asleep.
actor NightMonitor {
    static let shared = NightMonitor()

    private struct Progress: Codable {
        var processedUpTo: Date?
        var epochs: [Epoch] = []
    }

    private let recorder = CMSensorRecorder()
    private let planner = AlarmPlanner()
    private let key = "progress"

    @discardableResult
    func run(source: String) async -> String {
        guard CMSensorRecorder.isAccelerometerRecordingAvailable() else {
            return await report(nil, "\(source): registrazione non disponibile")
        }
        if CMSensorRecorder.authorizationStatus() == .denied {
            return await report(nil, "\(source): permesso movimento negato")
        }
        // Each call extends the recording; it continues while the app is suspended.
        recorder.recordAccelerometer(forDuration: 12 * 3600)

        let now = Date.now
        let windowStart = planner.windowStart(now: now)
        var progress = load()
        progress.epochs.removeAll { $0.start < windowStart }

        // New samples can take up to 3 minutes to become readable.
        let end = floorToMinute(now.addingTimeInterval(-3 * 60))
        var from = max(progress.processedUpTo ?? windowStart, windowStart)

        while from < end && !Task.isCancelled {
            let to = min(from.addingTimeInterval(10 * 60), end)
            progress.epochs += epochs(from: from, to: to)
            progress.processedUpTo = to
            save(progress)
            from = to
        }

        let lastHour = progress.epochs.suffix(60).map(\.activity).sorted()
        let median = lastHour.isEmpty ? 0 : lastHour[lastHour.count / 2]
        let onset = OnsetDetector().onset(
            in: progress.epochs.filter { $0.start < windowStart.addingTimeInterval(12 * 3600) })
        let found = onset.map { "addormentamento \($0.formatted(date: .omitted, time: .shortened))" }
            ?? "nessun addormentamento"
        let detail = "\(source): \(found), \(progress.epochs.count) min, movimento mediano \(String(format: "%.4f", median)) g"
        return await report(onset, detail)
    }

    private func report(_ onset: Date?, _ detail: String) async -> String {
        let wakes = UserDefaults.standard.integer(forKey: WatchDelegate.wakeCountKey)
        let conditions = await Diary.conditions()
        let full = "\(detail) | risvegli \(wakes), \(conditions)"
        Diary.add(full)
        await WatchLink.shared.send(onset: onset, detail: full)
        return detail
    }

    private func epochs(from: Date, to: Date) -> [Epoch] {
        guard let list = recorder.accelerometerData(from: from, to: to) else { return [] }
        // Running sums per minute: count, sum, sum of squares.
        var sums: [Date: (n: Double, sum: Double, squares: Double)] = [:]
        for element in list {
            guard let sample = element as? CMRecordedAccelerometerData,
                  sample.startDate >= from, sample.startDate < to else { continue }
            let a = sample.acceleration
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            let minute = floorToMinute(sample.startDate)
            var s = sums[minute] ?? (0, 0, 0)
            s = (s.n + 1, s.sum + magnitude, s.squares + magnitude * magnitude)
            sums[minute] = s
        }
        return sums.compactMap { minute, s -> Epoch? in
            // Skip minutes with less than half of the expected 3000 samples.
            guard s.n >= 1500 else { return nil }
            let mean = s.sum / s.n
            return Epoch(start: minute, activity: max(0, s.squares / s.n - mean * mean).squareRoot())
        }
        .sorted { $0.start < $1.start }
    }

    private func floorToMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    private func load() -> Progress {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(Progress.self, from: $0) } ?? Progress()
    }

    private func save(_ progress: Progress) {
        UserDefaults.standard.set(try? JSONEncoder().encode(progress), forKey: key)
    }
}
