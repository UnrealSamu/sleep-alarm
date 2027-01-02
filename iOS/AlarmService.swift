import AlarmKit
import Observation
import SleepCore
import SwiftUI

struct SleepAlarmMetadata: AlarmMetadata {}

/// What the Watch found out.
struct WatchReport {
    var onset: Date?
    var upTo: Date?
    var sentAt: Date
    var detail: String
    var diary: String?
    var problem: String?
}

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
        var testAlarm: Date?
        var testID: UUID?
        var again: RingAgain?
        /// When the Watch sent the latest report used.
        var lastSentAt: Date?
        /// How far the movement was read when the current onset was confirmed.
        var upTo: Date?
        var watchProblem: String?
        var problem: String?
        var problemAt: Date?
        var lastAutomation: Date?
        /// Only for the picture of the night.
        var moves: NightMoves?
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

    var authorization = "non richiesto"
    var isAuthorized: Bool { authorization == "concesso" }
    /// iOS asks only once: after a refusal only Settings can change it.
    var isDenied: Bool { authorization == "negato" }
    var onset: Date? { data.onset }
    var alarmDate: Date? { data.night?.alarmDate }
    var lastSync: Date? { data.lastSync }
    /// Nil also when it was only known from the log of an older version.
    var lastAutomation: Date? { data.lastAutomation.flatMap { $0 == .distantPast ? nil : $0 } }
    var log: [String] { data.log }

    private var duration: TimeInterval { Double(data.minutes) * 60 }

    /// Why there is no need to call the Watch.
    var reasonNotToCall: String? {
        if !enabled { return "la sveglia automatica è spenta" }
        if isCancelled(now: .now) { return "la sveglia di stanotte è stata cancellata" }
        let settled = planner.isSettled(
            onset: data.onset, upTo: data.upTo, alarm: alarmDate, duration: duration, now: .now)
        return settled && !isAlarmMissing ? "la sveglia è già a posto" : nil
    }

    /// The user deleted the alarm of this night.
    func isCancelled(now: Date) -> Bool {
        data.night?.cancelled == true && data.night?.nightKey == planner.nightKey(for: now)
    }

    /// iOS no longer has the alarm that should still ring.
    private var isAlarmMissing: Bool {
        guard let id = data.alarmID, let alarmDate, alarmDate > .now,
              let alarms = try? AlarmManager.shared.alarms else { return false }
        return !alarms.contains { $0.id == id }
    }

    /// What the user should know or fix, the most useful thing first.
    func warning(now: Date) -> String? {
        guard enabled else { return alarmDate ?? now > now ? data.problem : nil }
        guard isAuthorized else { return nil }
        guard let lastSync else { return "Apri l'app sul Watch per iniziare." }
        if let problem = data.watchProblem { return problem }
        guard let lastAutomation = data.lastAutomation else {
            return "Mancano le automazioni. In Comandi Rapidi creane due, alle 4:00 e alle 6:00, "
                + "con l'azione Cerca la sveglia ed Esegui subito."
        }
        if let alarmDate, alarmDate > now { return nil }
        if let problem = data.problem, let at = data.problemAt, now.timeIntervalSince(at) < 14 * 3600 {
            return problem
        }
        if let night = planner.finishedNight(now: now), data.night?.nightKey != night {
            let start = planner.windowStart(now: now)
            let reason = lastAutomation < start
                ? "le automazioni non sono partite. Controllale in Comandi Rapidi."
                : lastSync < start
                ? "il Watch non ha risposto. Di notte deve essere carico, al polso e vicino all'iPhone."
                : "non ho trovato l'ora in cui ti sei addormentato."
            return "Stanotte nessuna sveglia: \(reason)"
        }
        guard now.timeIntervalSince(lastSync) > 30 * 3600 else { return nil }
        return "Il Watch non risponde da più di un giorno. Controlla che l'icona sia sul quadrante."
    }

    /// The movements between the current onset and the alarm.
    var moves: [NightMove] {
        guard let night = data.moves, let onset, abs(night.onset.timeIntervalSince(onset)) < 60 else { return [] }
        return night.moves.filter { $0.date < alarmDate ?? .distantFuture }
    }

    /// After the alarm: the last part of the night has not arrived yet.
    var needsMoves: Bool {
        guard enabled, let onset, let alarmDate, onset < alarmDate, alarmDate <= .now,
              Date.now.timeIntervalSince(alarmDate) < 4 * 3600 else { return false }
        guard let night = data.moves, abs(night.onset.timeIntervalSince(onset)) < 60 else { return true }
        return night.upTo < alarmDate.addingTimeInterval(-10 * 60)
    }

    func receive(_ moves: NightMoves) {
        guard moves != data.moves else { return }
        data.moves = moves
        note("movimenti della notte ricevuti: \(moves.moves.count)")
    }

    /// One line for each movement, to compare the estimate with what the user remembers.
    var moveLines: [String] {
        moves.reversed().map { move in
            let time = move.date.formatted(date: .omitted, time: .shortened)
            let text = switch move.kind {
            case .turn: "girato (stima), avambraccio \(move.tilt)°, polso \(move.roll)°"
            case .lift: "braccio alzato a \(move.tilt)°, polso \(move.roll)°"
            case .up: "in piedi"
            }
            return "\(time)  \(text)"
        }
    }

    var watchDiary: [String] { data.watchDiary?.components(separatedBy: "\n") ?? [] }

    /// Everything needed to understand a night, ready to be pasted.
    var fullReport: String {
        """
        Sveglia automatica: \(enabled ? "sì" : "no"), durata \(minutes) min, permesso \(authorization)

        DIARIO DEL WATCH
        \(watchDiary.joined(separator: "\n"))

        MOVIMENTI
        \(moveLines.joined(separator: "\n"))

        REGISTRO DELL'IPHONE
        \(log.joined(separator: "\n"))
        """
    }

    var minutes: Int {
        get { data.minutes }
        set {
            data.minutes = newValue
            enqueue { service in
                await service.applyLatest()
                service.statusChanged()
            }
        }
    }

    var enabled: Bool {
        get { data.enabled }
        set {
            data.enabled = newValue
            enqueue { service in
                if newValue {
                    // Switching it on again also brings back a deleted alarm.
                    if service.data.night?.cancelled == true { service.data.night = nil }
                    await service.applyLatest()
                } else {
                    service.cancelAutomatic()
                }
                service.statusChanged()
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
                    note("notifiche non permesse: attivale in Impostazioni > Sonno Pieno")
                }
            }
        }
    }

    var testUntil: Date { data.testUntil ?? .distantPast }
    /// Nil from 15 minutes after the test, when the icon stops showing it.
    var testAlarmDate: Date? { data.testAlarm.flatMap { $0 > .now.addingTimeInterval(-15 * 60) ? $0 : nil } }

    /// Tells the Watch, which shows the alarm too.
    @ObservationIgnored var statusChanged: @MainActor () -> Void = {}

    init() {
        data = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        // Older versions only wrote the automations in the log.
        if data.lastAutomation == nil, data.log.contains(where: { $0.contains("AVVIO AUTOMATICO") }) {
            data.lastAutomation = .distantPast
        }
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
            // An onset may have arrived while the permission was missing.
            await service.applyLatest()
            service.statusChanged()
        }
    }

    func refreshAuthorization() {
        switch AlarmManager.shared.authorizationState {
        case .authorized: authorization = "concesso"
        case .denied: authorization = "negato"
        case .notDetermined: authorization = "non richiesto"
        @unknown default: authorization = "sconosciuto"
        }
    }

    func automationStarted() { data.lastAutomation = .now }

    /// Waits until every report received so far has been used.
    func finish() async { await last?.value }

    /// Called for every report from the Watch, which sends each one twice and may
    /// deliver an old one after a newer one: only newer ones are used.
    func receive(_ report: WatchReport, route: String) async {
        // A wrong clock must not block the reports that follow.
        if let latest = data.lastSentAt, latest < .now.addingTimeInterval(60), report.sentAt <= latest {
            if report.sentAt < latest { note("arrivato dopo uno più recente, non usato: \(report.detail) [\(route)]") }
            return await finish()
        }
        data.lastSentAt = report.sentAt
        data.lastSync = .now
        data.watchProblem = report.problem
        if let diary = report.diary { data.watchDiary = diary }
        let short = report.detail.components(separatedBy: " | ").first ?? report.detail
        note("Watch: \(report.detail) [\(route)]", alert: "Risposta del Watch RICEVUTA. \(short)")
        await enqueue { service in
            if let onset = report.onset {
                service.data.onset = onset
                service.data.upTo = report.upTo
                await service.apply(onset: onset)
            } else if report.upTo != nil {
                // The onset known so far may have been withdrawn. The alarm stays, for
                // safety, but the Watch must be asked again.
                service.data.upTo = nil
            }
        }.value
    }

    // MARK: - Ringing again

    /// When the alarm was stopped, while it is still going to ring again.
    var stoppedAt: Date? { data.again.flatMap { $0.isPending(now: .now) ? $0.stoppedAt : nil } }

    /// Returns only when iOS has the new alarm, or after a stop that needs none.
    func ringAgain(after stopped: UUID) async {
        let now = Date.now
        await enqueue { service in
            // iOS told the same stop twice.
            if service.data.again?.stoppedID == stopped { return }
            let isTest = stopped == service.data.testID
            guard isTest || stopped == service.data.alarmID || stopped == service.data.again?.ringID,
                  var again = RingAgain.next(after: stopped, isTest: isTest, previous: service.data.again, now: now)
            else { return service.note("la sveglia non risuona più") }
            do {
                again.ringID = try await service.create(at: again.ringsAt, title: "Sveglia, di nuovo")
                service.data.again = again
                service.note("la sveglia risuona alle \(again.ringsAt.formatted(date: .omitted, time: .standard)), "
                    + "se non ti alzi (\(again.count)ª volta)")
            } catch {
                service.note("ERRORE, la sveglia non risuona: \(error.localizedDescription)")
            }
        }.value
    }

    /// The Watch counted the steps after the stop.
    func receive(steps: Int, since: Date) async {
        await enqueue { service in
            guard let again = service.data.again, again.isPending(now: .now) else { return }
            if again.isUp(steps: steps, since: since) {
                service.cancelAgain("in piedi, \(steps) passi")
            } else {
                service.note("passi dopo la sveglia: \(steps), risuona ancora")
            }
        }.value
    }

    /// Whoever opens the app is awake.
    func appOpened() {
        enqueue { $0.cancelAgain("app aperta") }
    }

    private func cancelAgain(_ reason: String) {
        guard let again = data.again, again.isPending(now: .now), let id = again.ringID else { return }
        do {
            try AlarmManager.shared.cancel(id: id)
            data.again?.ringID = nil
            note("la sveglia non risuona: \(reason)")
            statusChanged()
        } catch {
            note("errore cancellazione: \(error.localizedDescription)")
        }
    }

    func testAlarm() {
        enqueue { service in
            do {
                let date = Date.now.addingTimeInterval(120)
                service.data.testID = try await service.create(at: date, title: "Prova")
                service.note("sveglia di prova tra 2 minuti")
                service.data.testAlarm = date
                service.statusChanged()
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
                service.data.testAlarm = nil
                service.data.testID = nil
                service.data.again?.ringID = nil
                if let night = service.data.night, let alarm = night.alarmDate, alarm > .now {
                    service.data.night = NightState(nightKey: night.nightKey, cancelled: true)
                }
                service.note("tutte le sveglie dell'app cancellate")
            } catch {
                service.note("errore cancellazione: \(error.localizedDescription)")
            }
            service.statusChanged()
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

    private func applyLatest() async {
        if let onset = data.onset { await apply(onset: onset) }
    }

    private func apply(onset: Date) async {
        guard data.enabled else { return }
        if isAlarmMissing {
            note("iOS non ha più la sveglia: la imposto di nuovo")
            data.night?.alarmDate = nil
        }
        let decision = planner.decide(onset: onset, duration: duration, state: data.night, now: .now)
        switch decision {
        case .schedule(let date):
            await schedule(date, night: planner.nightKey(for: onset))
        case .keep:
            break
        case .tooLate(let target):
            let time = target.formatted(date: .omitted, time: .shortened)
            note("dati arrivati troppo tardi: la sveglia era alle \(time)")
            // With a shorter sleep the time may be past while the alarm set before is still there.
            if (alarmDate ?? .distantPast) <= .now {
                warn("Sveglia non impostata: doveva suonare alle \(time), ma i dati del Watch sono arrivati dopo.")
            }
        case .ignore(let reason):
            note("ignorato: \(reason)")
        }
    }

    /// New alarm first, old one cancelled only after success.
    private func schedule(_ date: Date, night: String) async {
        do {
            let id = try await create(at: date, title: "Sveglia")
            let previous = data.alarmID
            data.alarmID = id
            data.night = NightState(nightKey: night, alarmDate: date)
            data.problem = nil
            if let previous { try? AlarmManager.shared.cancel(id: previous) }
            note("sveglia impostata alle \(date.formatted(date: .omitted, time: .shortened))")
            // The report may have come through the queue, which carries no answer.
            statusChanged()
        } catch {
            note("ERRORE nel creare la sveglia: \(error.localizedDescription)")
            warn("iOS non ha accettato la sveglia. Per stanotte usa quella dell'app Orologio.")
        }
    }

    private func warn(_ problem: String) {
        data.problem = problem
        data.problemAt = .now
    }

    private func create(at date: Date, title: LocalizedStringResource) async throws -> UUID {
        let alert = AlarmPresentation.Alert(title: title, secondaryButton: nil, secondaryButtonBehavior: nil)
        let attributes = AlarmAttributes<SleepAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert), metadata: SleepAlarmMetadata(), tintColor: .indigo)
        let id = UUID()
        let configuration = AlarmManager.AlarmConfiguration.alarm(
            schedule: .fixed(date), attributes: attributes, stopIntent: StopAlarmIntent(alarmID: id.uuidString))
        _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
        return id
    }

    private func cancelAutomatic() {
        if data.again?.isTest == false { cancelAgain("sveglia automatica spenta") }
        guard let id = data.alarmID, let alarmDate, alarmDate > .now else { return }
        do {
            // Without the alarm in iOS there is nothing to cancel.
            if !isAlarmMissing { try AlarmManager.shared.cancel(id: id) }
            data.alarmID = nil
            data.night = nil
            note("automatismo disattivato, sveglia cancellata")
        } catch {
            note("errore cancellazione: \(error.localizedDescription)")
            warn("La sveglia già impostata non si è cancellata. Usa Cancella le sveglie in Dettagli.")
        }
    }
}
