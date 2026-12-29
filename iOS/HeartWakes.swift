import HealthKit
import Observation
import SleepCore
import UIKit

/// Test only: writes down when iOS wakes the app for a new heart rate, to find out
/// whether this could replace the silent audio. It never touches the alarm.
@MainActor
@Observable
final class HeartWakes {
    private static let key = "heartWakes"
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let type = HKQuantityType(.heartRate)
    @ObservationIgnored private var query: HKObserverQuery?
    @ObservationIgnored private var firstCall = true
    @ObservationIgnored private let audioActive: () -> Bool

    private(set) var status = "spenta"
    /// Oldest first.
    private(set) var wakes: [Wake] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(wakes), forKey: Self.key) }
    }

    init(audioActive: @escaping () -> Bool) {
        self.audioActive = audioActive
        wakes = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([Wake].self, from: $0) } ?? []
    }

    /// Called at every launch, as iOS requires, and when the option changes.
    func apply(enabled: Bool) {
        guard HKHealthStore.isHealthDataAvailable() else {
            status = "Salute non disponibile"
            return
        }
        if enabled { start() } else { stop() }
    }

    private func start() {
        guard query == nil else { return }
        status = "in attesa di Apple"
        let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
            Task { @MainActor in
                self?.received(error)
                // Without this, iOS stops waking the app after three times.
                completion()
            }
        }
        self.query = query
        store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: .immediate) { [weak self] success, error in
            let reason = error?.localizedDescription ?? "nessun motivo indicato"
            Task { @MainActor in
                guard let self, self.query != nil else { return }
                if success {
                    self.status = "attiva"
                } else {
                    self.fail(reason)
                }
            }
        }
    }

    private func stop() {
        status = "spenta"
        guard let query else { return }
        store.stop(query)
        self.query = nil
        store.disableBackgroundDelivery(for: type) { _, _ in }
    }

    /// The query is dropped, so opening the page tries again.
    private func fail(_ reason: String) {
        if let query { store.stop(query) }
        query = nil
        status = "non riuscita: \(reason)"
    }

    private func received(_ error: Error?) {
        // With the iPhone locked Health can be unreadable for a while: the wake still counts.
        if let error, (error as? HKError)?.code != .errorDatabaseInaccessible {
            return fail(error.localizedDescription)
        }
        let launched = firstCall
        firstCall = false
        guard UIApplication.shared.applicationState == .background else { return }
        // Several measurements arriving together are one wake.
        if let last = wakes.last, Date.now.timeIntervalSince(last.date) < 60 { return }
        let wake = Wake(date: .now, audio: audioActive(), launched: launched)
        wakes = Array((wakes + [wake]).suffix(600))
    }

    // MARK: - Results

    func summary(onset: Date?, alarm: Date?) -> String {
        guard let onset, let alarm, alarm > onset else { return "Manca una notte da valutare." }
        let end = min(alarm, .now)
        guard end > onset else { return "Manca una notte da valutare." }
        let night = wakes.filter { $0.date > onset && $0.date < end }
        let clean = night.filter { !$0.audio }.count
        let pause = Int(WakeLog.longestPause(wakes, from: onset, to: end) / 60)
        return "Durante il sonno: \(night.count) risvegli, \(clean) senza audio. Pausa più lunga: \(pause) min."
    }

    func line(_ wake: Wake) -> String {
        var text = wake.date.formatted(date: .numeric, time: .shortened)
        if wake.audio { text += ", audio attivo" }
        if wake.launched { text += ", app avviata da zero" }
        return text
    }

    func report(onset: Date?, alarm: Date?) -> String {
        let lines = wakes.suffix(200).reversed().map { line($0) }
        let head = ["", "", "RISVEGLI DAL BATTITO", "Prova \(status)", summary(onset: onset, alarm: alarm)]
        return (head + lines).joined(separator: "\n")
    }
}
