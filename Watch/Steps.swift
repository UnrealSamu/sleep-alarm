import CoreMotion
import Foundation

/// Tells getting up from moving in bed.
enum Steps {
    /// Filled from the queue of the pedometer.
    private final class Answers: @unchecked Sendable {
        private let lock = NSLock()
        private var walks: [DateInterval] = []
        private var count = 0

        func add(_ stretch: DateInterval, steps: Int) {
            lock.withLock {
                count += 1
                if steps >= 12 { walks.append(stretch) }
            }
        }

        var received: Int { lock.withLock { count } }
        var found: [DateInterval] { lock.withLock { walks.sorted { $0.start < $1.start } } }
    }

    /// Waits at most 3 seconds: an answer that never comes must not block the app.
    static func walks(among stretches: [DateInterval]) async -> [DateInterval] {
        guard CMPedometer.isStepCountingAvailable(), !stretches.isEmpty else { return [] }
        let pedometer = CMPedometer()
        let answers = Answers()
        let asked = stretches.suffix(60)
        for stretch in asked {
            pedometer.queryPedometerData(from: stretch.start, to: stretch.end) { data, _ in
                answers.add(stretch, steps: data?.numberOfSteps.intValue ?? 0)
            }
        }
        for _ in 0..<30 where answers.received < asked.count {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return withExtendedLifetime(pedometer) { answers.found }
    }

    /// Known at once, while the movement can be read only after 3 minutes. 0 when unknown.
    static func count(from: Date, to: Date) async -> Int {
        guard CMPedometer.isStepCountingAvailable(), from < to else { return 0 }
        let pedometer = CMPedometer()
        let total = Total()
        pedometer.queryPedometerData(from: from, to: to) { data, _ in
            total.set(data?.numberOfSteps.intValue ?? 0)
        }
        for _ in 0..<30 where total.value == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return withExtendedLifetime(pedometer) { total.value ?? 0 }
    }

    private final class Total: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: Int?

        func set(_ steps: Int) { lock.withLock { self.steps = steps } }
        var value: Int? { lock.withLock { steps } }
    }
}
