/// Keys of the dictionaries exchanged by the Watch and the iPhone.
enum Report {
    static let onset = "onset"
    static let detail = "detail"
    static let sentAt = "sentAt"
    /// The last minute of movement that was read.
    static let upTo = "upTo"
    /// Something the user must fix on the Watch, ready to be shown.
    static let problem = "problem"
    /// The latest lines of the Watch diary, shown on the iPhone.
    static let diary = "diary"
    /// The movements of the night, sent on their own after the report.
    static let moves = "moves"
    /// iPhone to Watch: when the iPhone asked the Watch to wake up.
    static let poke = "poke"
    /// iPhone to Watch: the test mode is on until this time (0 when off).
    static let testUntil = "testUntil"
    /// iPhone to Watch, with the confirmation of a report and after every change of the
    /// alarm: whether the automatic alarm can ring, when it rings (0 when there is none)
    /// and how long to sleep. Only to be shown.
    static let ready = "ready"
    static let alarm = "alarm"
    static let minutes = "minutes"
    /// iPhone to Watch: when the test alarm rings (0 when there is none), so that the icon
    /// can be tried without waiting for a night.
    static let testAlarm = "testAlarm"
    /// iPhone to Watch: when the latest alarm was stopped, until the trace arrives (else 0).
    /// Sent back by the Watch with `trace`, the movement of the wrist around that moment.
    static let stopped = "stopped"
    static let trace = "trace"
}
