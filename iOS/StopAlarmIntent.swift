import AlarmKit
import AppIntents

/// Runs when the user stops the alarm with its button. Not every way of closing an alarm
/// runs it: without it the alarm does not ring again and the Watch learns later that it is morning.
struct StopAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Ferma la sveglia"
    static var isDiscoverable = false

    @Parameter(title: "Sveglia") var alarmID: String

    init() {}

    init(alarmID: String) { self.alarmID = alarmID }

    @MainActor
    func perform() async throws -> some IntentResult {
        // First of all the alarm must be silent, whatever happens next.
        if let id = UUID(uuidString: alarmID) { try? AlarmManager.shared.stop(id: id) }
        await AppCore.shared.pulse.alarmStopped(UUID(uuidString: alarmID))
        return .result()
    }
}
