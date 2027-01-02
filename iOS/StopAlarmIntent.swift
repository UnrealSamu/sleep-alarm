import AlarmKit
import AppIntents

/// Runs when the user stops the alarm with its button. Not every way of closing an alarm
/// runs it, so nothing depends on it: the Watch only learns sooner that it is morning.
struct StopAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Ferma la sveglia"
    static var isDiscoverable = false

    @Parameter(title: "Sveglia") var alarmID: String

    init() {}

    init(alarmID: String) { self.alarmID = alarmID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let stoppedAt = Date.now
        // First of all the alarm must be silent, whatever happens next.
        let id = UUID(uuidString: alarmID)
        let state = id.map(AlarmService.systemState) ?? "sconosciuta"
        if let id { try? AlarmManager.shared.stop(id: id) }
        await AppCore.shared.pulse.alarmStopped(id, at: stoppedAt, state: state)
        return .result()
    }
}
