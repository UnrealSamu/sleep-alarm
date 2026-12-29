import Foundation

/// One time iOS ran the app because Health received a new heart rate.
public struct Wake: Codable, Equatable, Sendable {
    public let date: Date
    /// The silent audio was already keeping the app running: this proves nothing.
    public let audio: Bool
    /// The app was not in memory. Something else may have started it.
    public let launched: Bool

    public init(date: Date, audio: Bool, launched: Bool) {
        self.date = date
        self.audio = audio
        self.launched = launched
    }
}

public enum WakeLog {
    /// Longest pause between `start` and `end`, edges included. Pauses that are
    /// entirely within the silent audio are left out.
    public static func longestPause(_ wakes: [Wake], from start: Date, to end: Date) -> TimeInterval {
        var longest: TimeInterval = 0
        var previous = start
        var previousAudio = false
        for wake in wakes.sorted(by: { $0.date < $1.date }) where wake.date > start && wake.date < end {
            if !(previousAudio && wake.audio) {
                longest = max(longest, wake.date.timeIntervalSince(previous))
            }
            previous = wake.date
            previousAudio = wake.audio
        }
        return max(longest, end.timeIntervalSince(previous))
    }
}
