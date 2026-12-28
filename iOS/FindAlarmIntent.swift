import AppIntents

/// The action used by the nightly Shortcuts automation. iOS starts the app in the
/// background to run it, and being an audio intent it may start the silent audio.
struct FindAlarmIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Cerca la sveglia"
    static var description = IntentDescription(
        "Chiede al Watch quando ti sei addormentato e imposta la sveglia.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await AppCore.shared.pulse.start()
        return .result()
    }
}
