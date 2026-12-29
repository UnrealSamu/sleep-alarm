import AlarmKit
import Observation
import SleepCore
import SwiftUI

struct SleepAlarmMetadata: AlarmMetadata {}

/// The only code allowed to schedule or cancel alarms.
@MainActor
@Observable
final class AlarmService {
    private struct Stored: Codable {
        var night: NightState?
        var alarmID: UUID?
        var onset: Date?
        var lastSync: Date?
        var minutes = 510
        var enabled = true
        var log: [String] = []
        /// Optional, so that data saved by older versions can still be read.
        var watchDiary: String?
        var testUntil: Date?
    }

    private static let key = "stored"
    private var data: Stored {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(data), forKey: Self.key)
        }
    }
    /// Operations run one at a time, in order: this prevents duplicate alarms.
    private var last: Task<Void, Never>?
    private let planner = AlarmPlanner()

    var authorization = "non richiesta"
    var onset: Date? { data.onset }
    var alarmDate: Date? { data.night?.alarmDate }
    var isManual: Bool { data.night?.manual ?? false }
    var lastSync: Date? { data.lastSync }
    var log: [String] { data.log }

    /// The alarm is set and the onset can no longer be rejected: the detector
    /// looks for a long awake period up to 110 minutes after it.
    var isSettled: Bool {
        guard let alarmDate, alarmDate > .now else { return false }
        if isManual { return true }
        guard let onset else { return false }
        return Date.now.timeIntervalSince(onset) > 2 * 3600
    }

    var watchDiary: [String] { data.watchDiary?.components(separatedBy: "\n") ?? [] }

    /// Everything needed to understand a night, ready to be pasted.
    var fullReport: String {
        """
        Sveglia automatica: \(enabled ? "sì" : "no"), durata \(minutes) min, permesso \(authorization)

        DIARIO DEL WATCH
        \(watchDiary.joined(separator: "\n"))

        REGISTRO DELL'IPHONE
        \(log.joined(separator: "\n"))
        """
    }

    var minutes: Int {
        get { data.minutes }
        set {
            data.minutes = newValue
            replan()
        }
    }

    var enabled: Bool {
        get { data.enabled }
        set {
            data.enabled = newValue
            if newValue {
                replan()
            } else {
                enqueue { await $0.cancelAutomatic() }
            }
        }
    }

    /// Notifies every step. Turns itself off after 2 hours, so it never disturbs the night.
    var testMode: Bool {
        get { testUntil > .now }
        set {
            data.testUntil = newValue ? .now.addingTimeInterval(2 * 3600) : nil
            guard newValue else { return }
            Task {
                if await TestAlerts.shared.askPermission() {
                    note("modalità di prova attiva per 2 ore")
                } else {
                    data.testUntil = nil
                    note("notifiche non permesse: attivale in Impostazioni > Sleep Alarm")
                }
            }
        }
    }

    var testUntil: Date { data.testUntil ?? .distantPast }

    init() {
        data = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        refreshAuthorization()
    }

    /// `alert` is the shorter text for the notification of the test mode.
    func note(_ text: String, alert: String? = nil) {
        if testMode { TestAlerts.shared.post("iPhone", alert ?? text) }
        let stamp = Date.now.formatted(date: .numeric, time: .standard)
        data.log = Array((["\(stamp)  \(text)"] + data.log).prefix(300))
    }

    func requestAuthorization() {
        enqueue { service in
            do {
                _ = try await AlarmManager.shared.requestAuthorization()
            } catch {
                service.note("errore autorizzazione: \(error.localizedDescription)")
            }
            service.refreshAuthorization()
        }
    }

    func refreshAuthorization() {
        switch AlarmManager.shared.authorizationState {
        case .authorized: authorization = "concessa"
        case .denied: authorization = "negata (Impostazioni > Sleep Alarm)"
        case .notDetermined: authorization = "non richiesta"
        @unknown default: authorization = "sconosciuta"
        }
    }

    /// Called for every report from the Watch.
    @discardableResult
    func receive(onset: Date?, detail: String, diary: String?) -> Task<Void, Never> {
        data.lastSync = .now
        if let diary { data.watchDiary = diary }
        note("Watch: \(detail)",
             alert: "Risposta del Watch RICEVUTA. \(detail.components(separatedBy: " | ").first ?? detail)")
        return enqueue { service in
            guard let onset else { return }
            service.data.onset = onset
            await service.apply(onset: onset)
        }
    }

    func setManual(_ date: Date) {
        enqueue { service in
            guard date > .now else {
                service.note("sveglia manuale nel passato, ignorata")
                return
            }
            let night = service.planner.nightKey(for: date.addingTimeInterval(-6 * 3600))
            await service.schedule(date, night: night, manual: true)
        }
    }

    func testAlarm() {
        enqueue { service in
            do {
                _ = try await service.create(at: .now.addingTimeInterval(120), title: "Prova")
                service.note("sveglia di prova tra 2 minuti")
            } catch {
                service.note("errore sveglia di prova: \(error.localizedDescription)")
            }
        }
    }

    func cancelAll() {
        enqueue { service in
            do {
                for alarm in try AlarmManager.shared.alarms {
                    try AlarmManager.shared.cancel(id: alarm.id)
                }
                service.data.alarmID = nil
                service.data.night = nil
                service.note("tutte le sveglie dell'app cancellate")
            } catch {
                service.note("errore cancellazione: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Private

    @discardableResult
    private func enqueue(_ work: @escaping @MainActor (AlarmService) async -> Void) -> Task<Void, Never> {
        let previous = last
        let task = Task { @MainActor in
            await previous?.value
            await work(self)
        }
        last = task
        return task
    }

    private func replan() {
        enqueue { service in
            guard let onset = service.data.onset else { return }
            await service.apply(onset: onset)
        }
    }

    private func apply(onset: Date) async {
        guard data.enabled else { return }
        let decision = planner.decide(
            onset: onset, duration: Double(data.minutes) * 60, state: data.night, now: .now)
        switch decision {
        case .schedule(let date):
            await schedule(date, night: planner.nightKey(for: onset), manual: false)
        case .keep:
            break
        case .tooLate(let target):
            note("dati arrivati troppo tardi: la sveglia era alle \(target.formatted(date: .omitted, time: .shortened))")
        case .ignore(let reason):
            note("ignorato: \(reason)")
        }
    }

    /// New alarm first, old one cancelled only after success.
    private func schedule(_ date: Date, night: String, manual: Bool) async {
        do {
            let id = try await create(at: date, title: "Sveglia")
            let previous = data.alarmID
            data.alarmID = id
            data.night = NightState(nightKey: night, alarmDate: date, manual: manual)
            if let previous { try? AlarmManager.shared.cancel(id: previous) }
            note("sveglia impostata alle \(date.formatted(date: .omitted, time: .shortened))\(manual ? " (manuale)" : "")")
        } catch {
            note("ERRORE nel creare la sveglia: \(error.localizedDescription)")
        }
    }

    private func create(at date: Date, title: LocalizedStringResource) async throws -> UUID {
        let alert = AlarmPresentation.Alert(title: title, secondaryButton: nil, secondaryButtonBehavior: nil)
        let attributes = AlarmAttributes<SleepAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert), metadata: SleepAlarmMetadata(), tintColor: .indigo)
        let configuration = AlarmManager.AlarmConfiguration.alarm(schedule: .fixed(date), attributes: attributes)
        let id = UUID()
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
        return id
    }

    private func cancelAutomatic() async {
        guard let id = data.alarmID, data.night?.manual == false else { return }
        try? AlarmManager.shared.cancel(id: id)
        data.alarmID = nil
        data.night = nil
        note("automatismo disattivato, sveglia cancellata")
    }
}
