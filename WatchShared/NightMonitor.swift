import CoreMotion
import Foundation
import SleepCore
import WatchKit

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

    /// Running sums of one minute.
    private struct Sums {
        var n = 0.0, sum = 0.0, squares = 0.0
        var x = 0.0, y = 0.0, z = 0.0
        /// The second being read: its mean shows how high the forearm is.
        private var sx = 0.0, sy = 0.0, sz = 0.0, count = 0
        private(set) var peak = 0

        mutating func add(x ax: Double, y ay: Double, z az: Double, magnitude: Double) {
            n += 1
            sum += magnitude
            squares += magnitude * magnitude
            x += ax
            y += ay
            z += az
            sx += ax
            sy += ay
            sz += az
            count += 1
            guard count == 50 else { return }
            peak = max(peak, Posture.tilt(x: sx, length: (sx * sx + sy * sy + sz * sz).squareRoot()))
            (sx, sy, sz, count) = (0, 0, 0, 0)
        }
    }

    private let recorder = CMSensorRecorder()
    private let planner = AlarmPlanner()
    private let key = "progress"
    private let morningKey = "morning"
    private let batteryKey = "battery"

    /// `limit` is how many seconds may be spent reading; the rest is read next time.
    func run(source: String, limit: TimeInterval) async -> NightResult {
        let battery = await Self.battery()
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
        let checks = remember(battery, since: windowStart)
        var progress = load()
        // From 8:00 to 20:00 there is nothing to look for: the movement is not read.
        let windowEnd = windowStart.addingTimeInterval(AlarmPlanner.windowLength)
        progress.epochs.removeAll { $0.start < windowStart || $0.start >= windowEnd }

        // New samples can take up to 3 minutes to become readable.
        let end = min(floorToMinute(now.addingTimeInterval(-3 * 60)), windowEnd)
        // Always resume after the last minute really read: samples that were not
        // available yet (for example right after a restart) must be asked for again.
        var from = max(progress.epochs.last?.start.addingTimeInterval(60) ?? windowStart, windowStart)

        var unsaved = 0
        while from < end && !Task.isCancelled && Date.now.timeIntervalSince(now) < limit {
            let to = min(from.addingTimeInterval(10 * 60), end)
            let new = autoreleasepool { epochs(from: from, to: to) }
            progress.epochs += new
            unsaved += new.count
            // Not at every step: with a whole night to read, saving takes time too.
            if unsaved >= 30 {
                save(progress)
                unsaved = 0
            }
            from = to
        }
        if unsaved > 0 { save(progress) }

        let charges = ChargeFinder().charges(in: progress.epochs, checks: checks)
        let lastHour = progress.epochs.suffix(60).map(\.activity).sorted()
        let median = lastHour.isEmpty ? 0 : lastHour[lastHour.count / 2]
        let onset = OnsetDetector().onset(in: progress.epochs, charging: charges)
        let found = onset.map { "sonno dalle \(Diary.time($0))" } ?? "sonno non ancora trovato"
        let upTo = progress.epochs.last.map { "dati fino alle \(Diary.time($0.start))" } ?? "nessun dato"
        let seconds = String(format: "%.1f", Date.now.timeIntervalSince(now))
        let charged = charges.last.map { charge in
            // Without a real end the watch is still on the charger.
            let end = charge.end > now ? "in corso" : "fino alle \(Diary.time(charge.end))"
            return "ricarica esclusa \(end), "
        } ?? ""
        let detail = "\(source): \(found), \(charged)\(progress.epochs.count) min, \(upTo), "
            + "movimento mediano \(String(format: "%.4f", median)) g, "
            + "calcolo \(seconds) s\(from < end ? " (da finire)" : "")"
        return NightResult(onset: onset, upTo: progress.epochs.last?.start, detail: detail)
    }

    /// Nil when watchOS does not tell.
    @MainActor
    private static func battery() -> BatteryCheck? {
        let device = WKInterfaceDevice.current()
        device.isBatteryMonitoringEnabled = true
        guard device.batteryState != .unknown, device.batteryLevel >= 0 else { return nil }
        return BatteryCheck(
            date: .now, charging: device.batteryState != .unplugged, level: Int((device.batteryLevel * 100).rounded()))
    }

    /// Adds the latest check to those of this night and of the 2 hours before it.
    private func remember(_ check: BatteryCheck?, since windowStart: Date) -> [BatteryCheck] {
        var checks = Store.defaults.data(forKey: batteryKey)
            .flatMap { try? JSONDecoder().decode([BatteryCheck].self, from: $0) } ?? []
        checks.removeAll { $0.date < windowStart.addingTimeInterval(-2 * 3600) }
        if let check { checks.append(check) }
        checks.sort { $0.date < $1.date }
        Store.defaults.set(try? JSONEncoder().encode(checks), forKey: batteryKey)
        return checks
    }

    /// The minutes from the onset to the alarm, for the picture of the night. After 8:00
    /// they are read only here and kept apart, so the search for the onset never sees them.
    func sleep(from onset: Date, to alarm: Date, limit: TimeInterval) -> [Epoch] {
        let began = Date.now
        let night = load().epochs
        let morning = planner.windowStart(now: onset).addingTimeInterval(AlarmPlanner.windowLength)
        var late = load(morningKey).epochs.filter { $0.start >= morning && $0.start < alarm }
        let end = min(floorToMinute(began.addingTimeInterval(-3 * 60)), alarm)
        var from = late.last?.start.addingTimeInterval(60) ?? morning
        while from < end && !Task.isCancelled && Date.now.timeIntervalSince(began) < limit {
            let to = min(from.addingTimeInterval(10 * 60), end)
            late += autoreleasepool { epochs(from: from, to: to) }
            from = to
        }
        save(Progress(epochs: late), morningKey)
        return (night + late).filter { $0.start >= onset && $0.start < alarm }
    }

    /// Nil while the samples are not readable yet.
    func trace(around stop: Date) -> String? {
        let from = stop.addingTimeInterval(-StopTrace.margin), to = stop.addingTimeInterval(StopTrace.margin)
        let age = Date.now.timeIntervalSince(to)
        guard age > 3 * 60 else { return nil }
        var trace = StopTrace()
        if let list = recorder.accelerometerData(from: from, to: to) {
            for element in list {
                guard let sample = element as? CMRecordedAccelerometerData else { continue }
                let a = sample.acceleration
                trace.add(offset: sample.startDate.timeIntervalSince(stop), x: a.x, y: a.y, z: a.z)
            }
        }
        guard trace.isEmpty else { return trace.text }
        // After so long nothing more will come. On the charger nothing is recorded.
        return age > 10 * 60 ? "nessun movimento registrato, forse il Watch era in carica" : nil
    }

    private func epochs(from: Date, to: Date) -> [Epoch] {
        guard let list = recorder.accelerometerData(from: from, to: to) else { return [] }
        var sums: [Date: Sums] = [:]
        for element in list {
            guard let sample = element as? CMRecordedAccelerometerData,
                  sample.startDate >= from, sample.startDate < to else { continue }
            let a = sample.acceleration
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            let minute = floorToMinute(sample.startDate)
            sums[minute, default: Sums()].add(x: a.x, y: a.y, z: a.z, magnitude: magnitude)
        }
        return sums.compactMap { minute, s -> Epoch? in
            // Skip minutes with less than half of the expected 3000 samples.
            guard s.n >= 1500 else { return nil }
            let mean = s.sum / s.n
            return Epoch(
                start: minute, activity: max(0, s.squares / s.n - mean * mean).squareRoot(),
                posture: Posture(x: s.x / s.n, y: s.y / s.n, z: s.z / s.n), peak: s.peak)
        }
        .sorted { $0.start < $1.start }
    }

    private func floorToMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    private func load(_ key: String? = nil) -> Progress {
        let saved = Store.defaults.data(forKey: key ?? self.key)
            .flatMap { try? JSONDecoder().decode(Progress.self, from: $0) } ?? Progress()
        let ordered = saved.epochs.ordered()
        // The cause is not known yet: the place helps to find it.
        if let place = zip(saved.epochs, ordered).first(where: { $0.start != $1.start }) {
            Diary.add("minuti salvati fuori ordine (\(key ?? self.key)): ne restano \(ordered.count) "
                + "su \(saved.epochs.count), primo \(Diary.time(place.0.start)) invece di \(Diary.time(place.1.start))")
        }
        return Progress(epochs: ordered)
    }

    private func save(_ progress: Progress, _ key: String? = nil) {
        Store.defaults.set(try? JSONEncoder().encode(progress), forKey: key ?? self.key)
    }
}
