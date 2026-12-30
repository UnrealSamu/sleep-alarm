import CoreMotion
import Foundation
import SleepCore

extension CMSensorDataList: @retroactive Sequence {
    public func makeIterator() -> NSFastEnumerationIterator {
        NSFastEnumerationIterator(self)
    }
}

struct NightResult: Sendable {
    var onset: Date?
    /// The last minute that was read.
    var upTo: Date?
    var detail: String
    /// Something the user must fix, shown on the iPhone.
    var problem: String?
}

/// Keeps the accelerometer recording, turns it into one value per minute
/// and looks for the moment the wearer fell asleep.
actor NightMonitor {
    static let shared = NightMonitor()

    private struct Progress: Codable {
        var epochs: [Epoch] = []
    }

    private let recorder = CMSensorRecorder()
    private let planner = AlarmPlanner()
    private let key = "progress"

    /// `limit` is how many seconds may be spent reading; the rest is read next time.
    func run(source: String, limit: TimeInterval) -> NightResult {
        guard CMSensorRecorder.isAccelerometerRecordingAvailable() else {
            return NightResult(detail: "\(source): registrazione non disponibile")
        }
        if CMSensorRecorder.authorizationStatus() == .denied {
            return NightResult(
                detail: "\(source): permesso movimento negato",
                problem: "Il Watch non può leggere il movimento. Consenti Movimento e fitness nelle sue Impostazioni.")
        }
        // Each call extends the recording; it continues while the app is suspended.
        recorder.recordAccelerometer(forDuration: 12 * 3600)

        let now = Date.now
        let windowStart = planner.windowStart(now: now)
        var progress = load()
        // From 8:00 to 20:00 there is nothing to look for: the movement is not read.
        let windowEnd = windowStart.addingTimeInterval(AlarmPlanner.windowLength)
        progress.epochs.removeAll { $0.start < windowStart || $0.start >= windowEnd }

        // New samples can take up to 3 minutes to become readable.
        let end = min(floorToMinute(now.addingTimeInterval(-3 * 60)), windowEnd)
        // Always resume after the last minute really read: samples that were not
        // available yet (for example right after a restart) must be asked for again.
        var from = max(progress.epochs.last?.start.addingTimeInterval(60) ?? windowStart, windowStart)

        while from < end && !Task.isCancelled && Date.now.timeIntervalSince(now) < limit {
            let to = min(from.addingTimeInterval(10 * 60), end)
            let new = autoreleasepool { epochs(from: from, to: to) }
            if !new.isEmpty {
                progress.epochs += new
                save(progress)
            }
            from = to
        }

        let lastHour = progress.epochs.suffix(60).map(\.activity).sorted()
        let median = lastHour.isEmpty ? 0 : lastHour[lastHour.count / 2]
        let onset = OnsetDetector().onset(in: progress.epochs)
        let found = onset.map { "addormentamento \(Diary.time($0))" } ?? "nessun addormentamento"
        let upTo = progress.epochs.last.map { "dati fino alle \(Diary.time($0.start))" } ?? "nessun dato"
        let seconds = String(format: "%.1f", Date.now.timeIntervalSince(now))
        let detail = "\(source): \(found), \(progress.epochs.count) min, \(upTo), "
            + "movimento mediano \(String(format: "%.4f", median)) g, "
            + "calcolo \(seconds) s\(from < end ? " (da finire)" : "")"
        return NightResult(onset: onset, upTo: progress.epochs.last?.start, detail: detail)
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
        Store.defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(Progress.self, from: $0) } ?? Progress()
    }

    private func save(_ progress: Progress) {
        Store.defaults.set(try? JSONEncoder().encode(progress), forKey: key)
    }
}
